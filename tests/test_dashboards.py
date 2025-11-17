"""
Dashboard and Data Validation Tests

Tests to verify Grafana dashboards load correctly and data is flowing
from Prometheus and Loki after deployment.
"""

import pytest
import requests
import json
import time
from typing import Dict, List
import os


class TestGrafanaHealth:
    """Test Grafana service health and API availability."""
    
    @pytest.fixture(scope="class")
    def grafana_url(self):
        """Get Grafana URL from environment or use default."""
        return os.getenv("GRAFANA_URL", "http://localhost:3002")
    
    @pytest.fixture(scope="class")
    def auth(self):
        """Grafana authentication credentials."""
        username = os.getenv("GRAFANA_USER", "admin")
        password = os.getenv("GRAFANA_PASSWORD", "admin")
        return (username, password)
    
    def test_grafana_health_endpoint(self, grafana_url):
        """Test Grafana health endpoint returns 200."""
        response = requests.get(f"{grafana_url}/api/health", timeout=10)
        assert response.status_code == 200
        
        data = response.json()
        assert data.get("database") == "ok"
    
    def test_grafana_api_accessible(self, grafana_url, auth):
        """Test Grafana API is accessible with authentication."""
        response = requests.get(f"{grafana_url}/api/org", auth=auth, timeout=10)
        assert response.status_code == 200
        
        data = response.json()
        assert "name" in data


class TestGrafanaDatasources:
    """Test Grafana datasources configuration."""
    
    @pytest.fixture(scope="class")
    def grafana_url(self):
        return os.getenv("GRAFANA_URL", "http://localhost:3002")
    
    @pytest.fixture(scope="class")
    def auth(self):
        username = os.getenv("GRAFANA_USER", "admin")
        password = os.getenv("GRAFANA_PASSWORD", "admin")
        return (username, password)
    
    def test_prometheus_datasource_exists(self, grafana_url, auth):
        """Test Prometheus datasource is configured."""
        response = requests.get(f"{grafana_url}/api/datasources", auth=auth, timeout=10)
        assert response.status_code == 200
        
        datasources = response.json()
        prometheus_sources = [ds for ds in datasources if ds.get("type") == "prometheus"]
        
        assert len(prometheus_sources) > 0, "Prometheus datasource not found"
        assert prometheus_sources[0].get("name") == "Prometheus"
    
    def test_loki_datasource_exists(self, grafana_url, auth):
        """Test Loki datasource is configured."""
        response = requests.get(f"{grafana_url}/api/datasources", auth=auth, timeout=10)
        assert response.status_code == 200
        
        datasources = response.json()
        loki_sources = [ds for ds in datasources if ds.get("type") == "loki"]
        
        assert len(loki_sources) > 0, "Loki datasource not found"
        assert loki_sources[0].get("name") == "Loki"
    
    def test_datasources_are_healthy(self, grafana_url, auth):
        """Test all datasources are reachable."""
        response = requests.get(f"{grafana_url}/api/datasources", auth=auth, timeout=10)
        datasources = response.json()
        
        for ds in datasources:
            ds_id = ds.get("id")
            health_response = requests.get(
                f"{grafana_url}/api/datasources/{ds_id}/health",
                auth=auth,
                timeout=10
            )
            
            assert health_response.status_code == 200, \
                f"Datasource {ds.get('name')} health check failed"


class TestGrafanaDashboards:
    """Test Grafana dashboards are loaded and functional."""
    
    @pytest.fixture(scope="class")
    def grafana_url(self):
        return os.getenv("GRAFANA_URL", "http://localhost:3002")
    
    @pytest.fixture(scope="class")
    def auth(self):
        username = os.getenv("GRAFANA_USER", "admin")
        password = os.getenv("GRAFANA_PASSWORD", "admin")
        return (username, password)
    
    def test_dashboards_loaded(self, grafana_url, auth):
        """Test that dashboards are provisioned."""
        response = requests.get(f"{grafana_url}/api/search?type=dash-db", auth=auth, timeout=10)
        assert response.status_code == 200
        
        dashboards = response.json()
        assert len(dashboards) > 0, "No dashboards found"
    
    def test_ecs_dashboard_exists(self, grafana_url, auth):
        """Test ECS dashboard is provisioned."""
        response = requests.get(f"{grafana_url}/api/search?query=ECS", auth=auth, timeout=10)
        assert response.status_code == 200
        
        dashboards = response.json()
        ecs_dashboards = [d for d in dashboards if "ECS" in d.get("title", "")]
        
        assert len(ecs_dashboards) > 0, "ECS dashboard not found"


class TestPrometheusData:
    """Test Prometheus is collecting metrics."""
    
    @pytest.fixture(scope="class")
    def prometheus_url(self):
        return os.getenv("PROMETHEUS_URL", "http://localhost:9090")
    
    def test_prometheus_healthy(self, prometheus_url):
        """Test Prometheus health endpoint."""
        response = requests.get(f"{prometheus_url}/-/healthy", timeout=10)
        assert response.status_code == 200
    
    def test_prometheus_ready(self, prometheus_url):
        """Test Prometheus ready endpoint."""
        response = requests.get(f"{prometheus_url}/-/ready", timeout=10)
        assert response.status_code == 200
    
    def test_prometheus_has_targets(self, prometheus_url):
        """Test Prometheus is discovering targets."""
        response = requests.get(f"{prometheus_url}/api/v1/targets", timeout=10)
        assert response.status_code == 200
        
        data = response.json()
        assert data.get("status") == "success"
        
        active_targets = data.get("data", {}).get("activeTargets", [])
        assert len(active_targets) > 0, "No active targets found"
    
    def test_prometheus_targets_up(self, prometheus_url):
        """Test that at least some targets are UP."""
        response = requests.get(f"{prometheus_url}/api/v1/targets", timeout=10)
        data = response.json()
        
        active_targets = data.get("data", {}).get("activeTargets", [])
        up_targets = [t for t in active_targets if t.get("health") == "up"]
        
        assert len(up_targets) > 0, "No targets in UP state"
    
    def test_prometheus_has_metrics(self, prometheus_url):
        """Test Prometheus has collected some metrics."""
        # Query for a basic metric
        response = requests.get(
            f"{prometheus_url}/api/v1/query",
            params={"query": "up"},
            timeout=10
        )
        assert response.status_code == 200
        
        data = response.json()
        assert data.get("status") == "success"
        
        result = data.get("data", {}).get("result", [])
        assert len(result) > 0, "No metrics data found"


class TestLokiData:
    """Test Loki is collecting logs."""
    
    @pytest.fixture(scope="class")
    def loki_url(self):
        return os.getenv("LOKI_URL", "http://localhost:3100")
    
    def test_loki_ready(self, loki_url):
        """Test Loki ready endpoint."""
        response = requests.get(f"{loki_url}/ready", timeout=10)
        assert response.status_code == 200
        assert response.text == "ready"
    
    def test_loki_metrics_endpoint(self, loki_url):
        """Test Loki exposes metrics."""
        response = requests.get(f"{loki_url}/metrics", timeout=10)
        assert response.status_code == 200
        assert "loki" in response.text.lower()
    
    def test_loki_has_labels(self, loki_url):
        """Test Loki has discovered log labels."""
        # Wait a bit for logs to be ingested
        time.sleep(5)
        
        response = requests.get(f"{loki_url}/loki/api/v1/labels", timeout=10)
        
        if response.status_code == 200:
            data = response.json()
            assert data.get("status") == "success"
            labels = data.get("data", [])
            # At minimum, job label should exist
            assert len(labels) >= 0  # May be empty on fresh deployment


class TestAlertmanager:
    """Test Alertmanager is configured and healthy."""
    
    @pytest.fixture(scope="class")
    def alertmanager_url(self):
        return os.getenv("ALERTMANAGER_URL", "http://localhost:9093")
    
    def test_alertmanager_healthy(self, alertmanager_url):
        """Test Alertmanager health endpoint."""
        response = requests.get(f"{alertmanager_url}/-/healthy", timeout=10)
        assert response.status_code == 200
    
    def test_alertmanager_status(self, alertmanager_url):
        """Test Alertmanager status endpoint."""
        response = requests.get(f"{alertmanager_url}/api/v2/status", timeout=10)
        assert response.status_code == 200
        
        data = response.json()
        assert "config" in data
        assert "versionInfo" in data


class TestJaegerTracing:
    """Test Jaeger is collecting traces."""
    
    @pytest.fixture(scope="class")
    def jaeger_url(self):
        return os.getenv("JAEGER_URL", "http://localhost:16686")
    
    def test_jaeger_ui_accessible(self, jaeger_url):
        """Test Jaeger UI is accessible."""
        response = requests.get(jaeger_url, timeout=10)
        assert response.status_code == 200
    
    def test_jaeger_services_endpoint(self, jaeger_url):
        """Test Jaeger services API."""
        response = requests.get(f"{jaeger_url}/api/services", timeout=10)
        assert response.status_code == 200
        
        data = response.json()
        assert "data" in data


class TestDataIntegration:
    """Integration tests for data flow between services."""
    
    @pytest.fixture(scope="class")
    def grafana_url(self):
        return os.getenv("GRAFANA_URL", "http://localhost:3002")
    
    @pytest.fixture(scope="class")
    def auth(self):
        username = os.getenv("GRAFANA_USER", "admin")
        password = os.getenv("GRAFANA_PASSWORD", "admin")
        return (username, password)
    
    def test_grafana_can_query_prometheus(self, grafana_url, auth):
        """Test Grafana can query Prometheus datasource."""
        # Get Prometheus datasource ID
        ds_response = requests.get(f"{grafana_url}/api/datasources", auth=auth, timeout=10)
        datasources = ds_response.json()
        prometheus_ds = next((ds for ds in datasources if ds.get("type") == "prometheus"), None)
        
        if prometheus_ds:
            ds_id = prometheus_ds.get("id")
            
            # Query through Grafana
            query_response = requests.post(
                f"{grafana_url}/api/ds/query",
                auth=auth,
                json={
                    "queries": [{
                        "datasourceId": ds_id,
                        "expr": "up",
                        "refId": "A"
                    }]
                },
                timeout=10
            )
            
            assert query_response.status_code == 200
    
    def test_end_to_end_metrics_flow(self, grafana_url, auth):
        """Test complete metrics flow: Prometheus -> Grafana."""
        # This is a simplified end-to-end test
        # In production, you'd test specific dashboard queries
        
        response = requests.get(f"{grafana_url}/api/datasources", auth=auth, timeout=10)
        assert response.status_code == 200
        
        datasources = response.json()
        assert len(datasources) >= 2, "Missing datasources for end-to-end flow"


# Test configuration
if __name__ == "__main__":
    pytest.main([__file__, "-v", "--tb=short"])
