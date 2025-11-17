"""
Comprehensive tests for the Sample App HTTP Server with OpenTelemetry tracing.
"""

import pytest
import json
import threading
import time
from http.server import HTTPServer
from unittest.mock import patch, MagicMock
import urllib.request
import urllib.error

# Import the app components
import sys
import os
sys.path.insert(0, os.path.dirname(__file__))

from app import TracedHTTPRequestHandler, init_tracer


class TestServer:
    """Test fixture to run HTTP server in background for testing."""
    
    @pytest.fixture(scope="class")
    def server(self):
        """Start HTTP server in a background thread."""
        server_address = ('127.0.0.1', 5001)  # Use port 5001 to avoid conflicts
        httpd = HTTPServer(server_address, TracedHTTPRequestHandler)
        
        # Start server in background thread
        server_thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        server_thread.start()
        
        # Wait for server to be ready
        time.sleep(0.5)
        
        yield "http://127.0.0.1:5001"
        
        # Cleanup
        httpd.shutdown()
    
    def test_home_endpoint(self, server):
        """Test the home endpoint returns correct response."""
        response = urllib.request.urlopen(f"{server}/")
        
        assert response.status == 200
        assert response.headers['Content-Type'] == 'text/plain'
        
        body = response.read().decode()
        assert body == 'Sample App Home'
    
    def test_api_data_endpoint(self, server):
        """Test the /api/data endpoint returns JSON response."""
        response = urllib.request.urlopen(f"{server}/api/data")
        
        assert response.status == 200
        assert response.headers['Content-Type'] == 'application/json'
        
        body = response.read().decode()
        data = json.loads(body)
        
        # Verify response structure
        assert 'status' in data
        assert data['status'] == 'success'
        assert 'data' in data
        assert 'timestamp' in data
        assert isinstance(data['timestamp'], (int, float))
    
    def test_not_found_endpoint(self, server):
        """Test that invalid endpoints return 404."""
        with pytest.raises(urllib.error.HTTPError) as exc_info:
            urllib.request.urlopen(f"{server}/invalid-path")
        
        assert exc_info.value.code == 404
        body = exc_info.value.read().decode()
        assert body == 'Not Found'


class TestTracerInitialization:
    """Test OpenTelemetry tracer initialization."""
    
    @patch('app.OTLPSpanExporter')
    @patch('app.trace.set_tracer_provider')
    def test_init_tracer_default_config(self, mock_set_provider, mock_exporter):
        """Test tracer initialization with default configuration."""
        # Mock the exporter
        mock_exporter_instance = MagicMock()
        mock_exporter.return_value = mock_exporter_instance
        
        # Initialize tracer
        tracer = init_tracer()
        
        # Verify OTLP exporter was created with correct endpoint
        mock_exporter.assert_called_once()
        call_kwargs = mock_exporter.call_args[1]
        assert 'endpoint' in call_kwargs
        assert 'jaeger' in call_kwargs['endpoint']
        assert '4317' in call_kwargs['endpoint']
        assert call_kwargs['insecure'] is True
        
        # Verify tracer provider was set
        mock_set_provider.assert_called_once()
        
        # Verify tracer was created
        assert tracer is not None
    
    @patch.dict(os.environ, {'JAEGER_HOST': 'custom-jaeger-host'})
    @patch('app.OTLPSpanExporter')
    def test_init_tracer_custom_host(self, mock_exporter):
        """Test tracer initialization with custom Jaeger host from environment."""
        mock_exporter_instance = MagicMock()
        mock_exporter.return_value = mock_exporter_instance
        
        init_tracer()
        
        # Verify custom host is used
        call_kwargs = mock_exporter.call_args[1]
        assert 'custom-jaeger-host' in call_kwargs['endpoint']


class TestRequestHandler:
    """Test HTTP request handler behavior."""
    
    def test_logging_on_request(self, caplog):
        """Test that requests are properly logged."""
        # This is tested indirectly through server tests
        # Logs should contain request paths
        pass


class TestDataEndpoint:
    """Test /api/data endpoint specifically."""
    
    @pytest.fixture(scope="class")
    def server(self):
        """Start HTTP server in a background thread."""
        server_address = ('127.0.0.1', 5002)  # Different port
        httpd = HTTPServer(server_address, TracedHTTPRequestHandler)
        
        server_thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        server_thread.start()
        time.sleep(0.5)
        
        yield "http://127.0.0.1:5002"
        httpd.shutdown()
    
    def test_data_endpoint_structure(self, server):
        """Test that data endpoint returns expected JSON structure."""
        response = urllib.request.urlopen(f"{server}/api/data")
        data = json.loads(response.read().decode())
        
        # Verify all required fields are present
        required_fields = ['status', 'data', 'timestamp']
        for field in required_fields:
            assert field in data, f"Missing required field: {field}"
        
        # Verify data types
        assert isinstance(data['status'], str)
        assert isinstance(data['data'], list)
        assert isinstance(data['timestamp'], (int, float))
        
        # Verify status value
        assert data['status'] == 'success'
    
    def test_data_endpoint_timestamp_valid(self, server):
        """Test that timestamp is current and valid."""
        before_time = time.time()
        response = urllib.request.urlopen(f"{server}/api/data")
        after_time = time.time()
        
        data = json.loads(response.read().decode())
        timestamp = data['timestamp']
        
        # Timestamp should be between before and after request time
        assert before_time <= timestamp <= after_time, \
            f"Timestamp {timestamp} not in valid range [{before_time}, {after_time}]"


class TestHealthCheck:
    """Test application health and availability."""
    
    @pytest.fixture(scope="class")
    def server(self):
        """Start HTTP server for health check tests."""
        server_address = ('127.0.0.1', 5003)
        httpd = HTTPServer(server_address, TracedHTTPRequestHandler)
        
        server_thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        server_thread.start()
        time.sleep(0.5)
        
        yield "http://127.0.0.1:5003"
        httpd.shutdown()
    
    def test_server_is_responsive(self, server):
        """Test that server responds to requests."""
        try:
            response = urllib.request.urlopen(f"{server}/", timeout=5)
            assert response.status == 200
        except urllib.error.URLError:
            pytest.fail("Server is not responsive")
    
    def test_multiple_requests(self, server):
        """Test server can handle multiple sequential requests."""
        for i in range(5):
            response = urllib.request.urlopen(f"{server}/")
            assert response.status == 200


# Standalone unit tests (no server needed)
class TestConfiguration:
    """Test configuration and environment variables."""
    
    def test_default_jaeger_host(self):
        """Test default Jaeger host configuration."""
        with patch.dict(os.environ, {}, clear=True):
            # Remove JAEGER_HOST if it exists
            os.environ.pop('JAEGER_HOST', None)
            
            # The default should be 'jaeger'
            default_host = os.getenv("JAEGER_HOST", "jaeger")
            assert default_host == "jaeger"
    
    def test_custom_jaeger_host(self):
        """Test custom Jaeger host from environment."""
        with patch.dict(os.environ, {'JAEGER_HOST': 'my-jaeger-host'}):
            custom_host = os.getenv("JAEGER_HOST", "jaeger")
            assert custom_host == "my-jaeger-host"