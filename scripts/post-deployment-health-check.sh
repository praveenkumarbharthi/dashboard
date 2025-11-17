#!/bin/bash

################################################################################
# Post-Deployment Health Check Script
# 
# This script validates that all observability services are healthy after
# Terraform deployment and Docker Compose startup.
#
# Usage: ./post-deployment-health-check.sh <EC2_PUBLIC_IP>
################################################################################

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Configuration
EC2_IP="${1:-}"
MAX_RETRIES=30
RETRY_DELAY=10

if [ -z "$EC2_IP" ]; then
    echo -e "${RED}Error: EC2 IP address required${NC}"
    echo "Usage: $0 <EC2_PUBLIC_IP>"
    exit 1
fi

echo "=========================================="
echo "Post-Deployment Health Check"
echo "Target: $EC2_IP"
echo "=========================================="

# Function to check HTTP endpoint
check_endpoint() {
    local name=$1
    local url=$2
    local expected_code=${3:-200}
    local retries=0
    
    echo -n "Checking $name... "
    
    while [ $retries -lt $MAX_RETRIES ]; do
        response=$(curl -s -o /dev/null -w "%{http_code}" "$url" 2>/dev/null || echo "000")
        
        if [ "$response" -eq "$expected_code" ]; then
            echo -e "${GREEN}✓ OK${NC} (HTTP $response)"
            return 0
        fi
        
        retries=$((retries + 1))
        if [ $retries -lt $MAX_RETRIES ]; then
            sleep $RETRY_DELAY
        fi
    done
    
    echo -e "${RED}✗ FAILED${NC} (HTTP $response)"
    return 1
}

# Function to check service via SSH
check_docker_service() {
    local service=$1
    echo -n "Checking Docker service: $service... "
    
    status=$(ssh -o StrictHostKeyChecking=no -i ~/.ssh/observability-key.pem ec2-user@$EC2_IP \
        "docker ps --filter name=$service --format '{{.Status}}'" 2>/dev/null || echo "Not found")
    
    if [[ "$status" == *"Up"* ]]; then
        echo -e "${GREEN}✓ Running${NC}"
        return 0
    else
        echo -e "${RED}✗ Not running${NC} ($status)"
        return 1
    fi
}

# Function to check Prometheus targets
check_prometheus_targets() {
    echo -n "Checking Prometheus targets... "
    
    targets=$(curl -s "http://$EC2_IP:9090/api/v1/targets" | grep -o '"health":"up"' | wc -l || echo "0")
    
    if [ "$targets" -gt 0 ]; then
        echo -e "${GREEN}✓ $targets targets UP${NC}"
        return 0
    else
        echo -e "${YELLOW}⚠ No targets found${NC}"
        return 1
    fi
}

# Function to check Loki ready
check_loki_ready() {
    echo -n "Checking Loki readiness... "
    
    response=$(curl -s "http://$EC2_IP:3100/ready" || echo "error")
    
    if [[ "$response" == "ready" ]]; then
        echo -e "${GREEN}✓ Ready${NC}"
        return 0
    else
        echo -e "${RED}✗ Not ready${NC}"
        return 1
    fi
}

# Function to verify Grafana datasources
check_grafana_datasources() {
    echo -n "Checking Grafana datasources... "
    
    # Wait for Grafana to be fully ready
    sleep 5
    
    datasources=$(curl -s -u admin:admin "http://$EC2_IP:3002/api/datasources" 2>/dev/null || echo "[]")
    count=$(echo "$datasources" | grep -o '"type"' | wc -l || echo "0")
    
    if [ "$count" -ge 2 ]; then
        echo -e "${GREEN}✓ $count datasources configured${NC}"
        return 0
    else
        echo -e "${YELLOW}⚠ Only $count datasources found${NC}"
        return 1
    fi
}

# Main health checks
echo ""
echo "=== Phase 1: Service Availability ==="

FAILED_CHECKS=0

check_endpoint "Grafana" "http://$EC2_IP:3002/api/health" 200 || ((FAILED_CHECKS++))
check_endpoint "Prometheus" "http://$EC2_IP:9090/-/healthy" 200 || ((FAILED_CHECKS++))
check_endpoint "Loki" "http://$EC2_IP:3100/ready" 200 || ((FAILED_CHECKS++))
check_endpoint "Alertmanager" "http://$EC2_IP:9093/-/healthy" 200 || ((FAILED_CHECKS++))
check_endpoint "Jaeger UI" "http://$EC2_IP:16686/" 200 || ((FAILED_CHECKS++))

echo ""
echo "=== Phase 2: Docker Container Status ==="

check_docker_service "grafana" || ((FAILED_CHECKS++))
check_docker_service "prometheus" || ((FAILED_CHECKS++))
check_docker_service "loki" || ((FAILED_CHECKS++))
check_docker_service "promtail" || ((FAILED_CHECKS++))
check_docker_service "alertmanager" || ((FAILED_CHECKS++))
check_docker_service "jaeger" || ((FAILED_CHECKS++))

echo ""
echo "=== Phase 3: Data Flow Validation ==="

check_prometheus_targets || ((FAILED_CHECKS++))
check_loki_ready || ((FAILED_CHECKS++))
check_grafana_datasources || ((FAILED_CHECKS++))

echo ""
echo "=== Phase 4: System Resources ==="

echo -n "Checking EC2 disk usage... "
disk_usage=$(ssh -o StrictHostKeyChecking=no -i ~/.ssh/observability-key.pem ec2-user@$EC2_IP \
    "df -h / | tail -1 | awk '{print \$5}' | sed 's/%//'" 2>/dev/null || echo "0")

if [ "$disk_usage" -lt 80 ]; then
    echo -e "${GREEN}✓ ${disk_usage}% used${NC}"
else
    echo -e "${YELLOW}⚠ ${disk_usage}% used (high)${NC}"
    ((FAILED_CHECKS++))
fi

echo -n "Checking EC2 memory usage... "
mem_usage=$(ssh -o StrictHostKeyChecking=no -i ~/.ssh/observability-key.pem ec2-user@$EC2_IP \
    "free | grep Mem | awk '{print int(\$3/\$2 * 100)}'" 2>/dev/null || echo "0")

if [ "$mem_usage" -lt 90 ]; then
    echo -e "${GREEN}✓ ${mem_usage}% used${NC}"
else
    echo -e "${YELLOW}⚠ ${mem_usage}% used (high)${NC}"
fi

echo ""
echo "=== Phase 5: Security Validation ==="

echo -n "Checking security group configuration... "
sg_check=$(aws ec2 describe-security-groups --filters "Name=tag:Name,Values=observability-sg" \
    --query 'SecurityGroups[0].IpPermissions[?FromPort==`22`].IpRanges[0].CidrIp' \
    --output text 2>/dev/null || echo "0.0.0.0/0")

if [[ "$sg_check" != "0.0.0.0/0" ]]; then
    echo -e "${GREEN}✓ SSH restricted to $sg_check${NC}"
else
    echo -e "${RED}✗ SSH open to the world!${NC}"
    ((FAILED_CHECKS++))
fi

echo -n "Checking S3 bucket encryption... "
bucket_name=$(terraform output -raw loki_s3_bucket 2>/dev/null || echo "")
if [ -n "$bucket_name" ]; then
    encryption=$(aws s3api get-bucket-encryption --bucket "$bucket_name" 2>/dev/null || echo "none")
    if [[ "$encryption" != "none" ]]; then
        echo -e "${GREEN}✓ Encryption enabled${NC}"
    else
        echo -e "${YELLOW}⚠ No encryption${NC}"
    fi
else
    echo -e "${YELLOW}⚠ Bucket not found${NC}"
fi

echo ""
echo "=========================================="
echo "Health Check Summary"
echo "=========================================="

if [ $FAILED_CHECKS -eq 0 ]; then
    echo -e "${GREEN}✓ All checks passed!${NC}"
    echo ""
    echo "Access URLs:"
    echo "  Grafana:      http://$EC2_IP:3002 (admin/admin)"
    echo "  Prometheus:   http://$EC2_IP:9090"
    echo "  Loki:         http://$EC2_IP:3100"
    echo "  Alertmanager: http://$EC2_IP:9093"
    echo "  Jaeger:       http://$EC2_IP:16686"
    echo ""
    echo -e "${GREEN}Deployment successful! 🎉${NC}"
    exit 0
else
    echo -e "${RED}✗ $FAILED_CHECKS checks failed${NC}"
    echo ""
    echo "Troubleshooting steps:"
    echo "  1. SSH into instance: ssh -i ~/.ssh/observability-key.pem ec2-user@$EC2_IP"
    echo "  2. Check logs: docker-compose -f docker-compose.prod.yml logs"
    echo "  3. Restart services: docker-compose -f docker-compose.prod.yml restart"
    echo ""
    exit 1
fi
