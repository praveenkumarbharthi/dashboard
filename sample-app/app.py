import time
import os
import logging
import json
from http.server import HTTPServer, BaseHTTPRequestHandler
# import requests  # Uncomment if you need to make external API calls

# Import OpenTelemetry
from opentelemetry import trace
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor
from opentelemetry.sdk.resources import Resource
from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import OTLPSpanExporter
from opentelemetry.trace.status import Status, StatusCode

# Set up logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

# Initialize OpenTelemetry tracer
def init_tracer():
    jaeger_host = os.getenv("JAEGER_HOST", "jaeger")
    jaeger_port = "4317"  # OTLP gRPC port
    
    # Create OTLP exporter
    otlp_endpoint = f"http://{jaeger_host}:{jaeger_port}"
    logger.info(f"Initializing OpenTelemetry with OTLP exporter to {otlp_endpoint}")
    
    # Configure the tracer
    resource = Resource.create({"service.name": "sample-service"})
    tracer_provider = TracerProvider(resource=resource)
    
    # Create OTLP exporter and add it to the tracer provider
    otlp_exporter = OTLPSpanExporter(endpoint=otlp_endpoint, insecure=True)
    tracer_provider.add_span_processor(BatchSpanProcessor(otlp_exporter))
    
    # Set the tracer provider
    trace.set_tracer_provider(tracer_provider)
    
    # Get a tracer
    return trace.get_tracer("sample-service-tracer")

# Initialize the tracer
tracer = init_tracer()

# HTTP Request Handler with tracing
class TracedHTTPRequestHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        logger.info(f"Received request: {self.path}")
        
        if self.path == '/':
            with tracer.start_as_current_span("home") as span:
                span.set_attribute("http.path", self.path)
                
                self.send_response(200)
                self.send_header('Content-Type', 'text/plain')
                self.end_headers()
                self.wfile.write(b'Sample App Home')
                
        elif self.path == '/api/data':
            with tracer.start_as_current_span("get_data") as span:
                span.set_attribute("http.path", self.path)
                span.add_event("processing_request")
                
                # Real application logic goes here
                logger.info("Processing /api/data request")
                
                # Example: Real database call (replace with your actual DB logic)
                # with tracer.start_as_current_span("database_call") as db_span:
                #     db_span.set_attribute("db.type", "postgresql")
                #     db_span.set_attribute("db.statement", "SELECT * FROM data")
                #     logger.info("Querying database")
                #     result = your_db.query("SELECT * FROM data")
                #     db_span.add_event("db_query_complete")
                
                # Example: Real external API call (replace with your actual API logic)
                # with tracer.start_as_current_span("external_api_call") as api_span:
                #     api_span.set_attribute("api.name", "payment-gateway")
                #     api_span.set_attribute("http.url", "https://api.example.com/v1/data")
                #     logger.info("Calling external API")
                #     response = requests.get("https://api.example.com/v1/data")
                #     api_span.add_event("api_call_complete")
                
                # Return actual data from your application
                response_data = {
                    "status": "success",
                    "data": [],  # Replace with actual data
                    "timestamp": time.time()
                }
                
                self.send_response(200)
                self.send_header('Content-Type', 'application/json')
                self.end_headers()
                self.wfile.write(json.dumps(response_data).encode())
                
        else:
            with tracer.start_as_current_span("not_found") as span:
                span.set_attribute("http.path", self.path)
                span.set_status(Status(StatusCode.ERROR))
                
                self.send_response(404)
                self.send_header('Content-Type', 'text/plain')
                self.end_headers()
                self.wfile.write(b'Not Found')

def run_server():
    server_address = ('', 5000)
    httpd = HTTPServer(server_address, TracedHTTPRequestHandler)
    logger.info('Starting HTTP server on port 5000...')
    httpd.serve_forever()

if __name__ == '__main__':
    # Run the HTTP server
    run_server()