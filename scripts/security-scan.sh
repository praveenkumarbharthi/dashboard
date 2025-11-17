#!/bin/bash

################################################################################
# Security Scanning Script
#
# Runs multiple security scanners to detect vulnerabilities:
# - Terraform scanning (tfsec, checkov)
# - Docker image scanning (trivy)
# - Secrets detection (git-secrets, trufflehog)
# - Dependency scanning
################################################################################

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Counters
TOTAL_ISSUES=0
CRITICAL_ISSUES=0
HIGH_ISSUES=0

echo "=========================================="
echo "Security Scanning Pipeline"
echo "=========================================="

# Function to print section headers
print_header() {
    echo ""
    echo -e "${BLUE}=== $1 ===${NC}"
    echo ""
}

# Function to check if command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

################################################################################
# 1. Terraform Security Scanning
################################################################################

print_header "1. Terraform Security Scanning"

# Install tfsec if not present
if ! command_exists tfsec; then
    echo "Installing tfsec..."
    brew install tfsec || {
        echo -e "${YELLOW}Warning: Could not install tfsec via brew. Skipping.${NC}"
    }
fi

# Run tfsec
if command_exists tfsec; then
    echo "Running tfsec..."
    if tfsec terraform/ --format=default --minimum-severity=MEDIUM; then
        echo -e "${GREEN}✓ tfsec: No issues found${NC}"
    else
        echo -e "${RED}✗ tfsec: Issues detected${NC}"
        ((TOTAL_ISSUES++))
        ((HIGH_ISSUES++))
    fi
else
    echo -e "${YELLOW}⚠ tfsec not available${NC}"
fi

# Install checkov if not present
if ! command_exists checkov; then
    echo "Installing checkov..."
    pip3 install checkov --quiet || {
        echo -e "${YELLOW}Warning: Could not install checkov. Skipping.${NC}"
    }
fi

# Run checkov
if command_exists checkov; then
    echo "Running checkov on Terraform..."
    if checkov -d terraform/ --quiet --compact; then
        echo -e "${GREEN}✓ checkov: No issues found${NC}"
    else
        echo -e "${RED}✗ checkov: Issues detected${NC}"
        ((TOTAL_ISSUES++))
        ((HIGH_ISSUES++))
    fi
else
    echo -e "${YELLOW}⚠ checkov not available${NC}"
fi

################################################################################
# 2. Docker Image Scanning
################################################################################

print_header "2. Docker Image Security Scanning"

# Install trivy if not present
if ! command_exists trivy; then
    echo "Installing trivy..."
    brew install aquasecurity/trivy/trivy || {
        echo -e "${YELLOW}Warning: Could not install trivy. Skipping.${NC}"
    }
fi

# Scan Docker images
if command_exists trivy; then
    echo "Scanning Dockerfile..."
    
    # Scan sample-app Dockerfile
    if [ -f "sample-app/Dockerfile" ]; then
        if trivy config sample-app/Dockerfile --severity HIGH,CRITICAL; then
            echo -e "${GREEN}✓ Dockerfile: No critical issues${NC}"
        else
            echo -e "${RED}✗ Dockerfile: Issues detected${NC}"
            ((TOTAL_ISSUES++))
            ((CRITICAL_ISSUES++))
        fi
    fi
    
    # Scan docker-compose files
    echo "Scanning docker-compose configurations..."
    for compose_file in docker-compose*.yml; do
        if [ -f "$compose_file" ]; then
            echo "  Checking $compose_file..."
            if trivy config "$compose_file" --severity HIGH,CRITICAL --quiet; then
                echo -e "  ${GREEN}✓ $compose_file: OK${NC}"
            else
                echo -e "  ${YELLOW}⚠ $compose_file: Issues found${NC}"
                ((TOTAL_ISSUES++))
            fi
        fi
    done
else
    echo -e "${YELLOW}⚠ trivy not available${NC}"
fi

################################################################################
# 3. Secrets Detection
################################################################################

print_header "3. Secrets Detection"

# Install git-secrets if not present
if ! command_exists git-secrets; then
    echo "Installing git-secrets..."
    brew install git-secrets || {
        echo -e "${YELLOW}Warning: Could not install git-secrets. Skipping.${NC}"
    }
fi

# Run git-secrets
if command_exists git-secrets; then
    echo "Setting up git-secrets..."
    git secrets --register-aws --global 2>/dev/null || true
    git secrets --install 2>/dev/null || true
    
    echo "Scanning for secrets with git-secrets..."
    if git secrets --scan; then
        echo -e "${GREEN}✓ git-secrets: No secrets detected${NC}"
    else
        echo -e "${RED}✗ git-secrets: Potential secrets found!${NC}"
        ((TOTAL_ISSUES++))
        ((CRITICAL_ISSUES++))
    fi
else
    echo -e "${YELLOW}⚠ git-secrets not available${NC}"
fi

# Alternative: Use grep for common patterns
echo "Scanning for hardcoded credentials..."
SECRETS_FOUND=0

# Check for AWS keys
if grep -r "AKIA[0-9A-Z]{16}" . --exclude-dir={.git,node_modules,venv} 2>/dev/null; then
    echo -e "${RED}✗ Potential AWS Access Key found!${NC}"
    ((SECRETS_FOUND++))
fi

# Check for private keys
if grep -r "BEGIN.*PRIVATE KEY" . --exclude-dir={.git,node_modules,venv} 2>/dev/null; then
    echo -e "${RED}✗ Potential private key found!${NC}"
    ((SECRETS_FOUND++))
fi

# Check for passwords in configs
if grep -ri "password.*=.*['\"]" --include="*.yml" --include="*.yaml" --include="*.conf" . --exclude-dir=.git 2>/dev/null | grep -v "your-password" | grep -v "example" | grep -v "changeme"; then
    echo -e "${YELLOW}⚠ Potential hardcoded passwords found${NC}"
    ((SECRETS_FOUND++))
fi

if [ $SECRETS_FOUND -eq 0 ]; then
    echo -e "${GREEN}✓ No hardcoded secrets detected${NC}"
else
    ((TOTAL_ISSUES++))
    ((CRITICAL_ISSUES++))
fi

################################################################################
# 4. Dependency Scanning
################################################################################

print_header "4. Dependency Vulnerability Scanning"

# Scan Python dependencies
if [ -f "sample-app/requirements.txt" ]; then
    echo "Scanning Python dependencies..."
    
    # Install safety if not present
    if ! command_exists safety; then
        pip3 install safety --quiet || true
    fi
    
    if command_exists safety; then
        if safety check --file=sample-app/requirements.txt --output=text; then
            echo -e "${GREEN}✓ Python dependencies: No known vulnerabilities${NC}"
        else
            echo -e "${RED}✗ Python dependencies: Vulnerabilities detected${NC}"
            ((TOTAL_ISSUES++))
            ((HIGH_ISSUES++))
        fi
    else
        echo -e "${YELLOW}⚠ safety not available for Python scanning${NC}"
    fi
fi

################################################################################
# 5. Configuration Security
################################################################################

print_header "5. Configuration Security Checks"

echo "Checking file permissions..."
PERM_ISSUES=0

# Check for world-writable files
if find . -type f -perm -002 -not -path "./.git/*" 2>/dev/null | grep -q .; then
    echo -e "${YELLOW}⚠ World-writable files found${NC}"
    find . -type f -perm -002 -not -path "./.git/*" 2>/dev/null
    ((PERM_ISSUES++))
fi

# Check for private key permissions
if find . -name "*.pem" -o -name "*.key" 2>/dev/null | while read file; do
    perm=$(stat -f "%A" "$file" 2>/dev/null || stat -c "%a" "$file" 2>/dev/null)
    if [ "$perm" != "400" ] && [ "$perm" != "600" ]; then
        echo -e "${RED}✗ Insecure permissions on $file: $perm${NC}"
        ((PERM_ISSUES++))
    fi
done; then
    :
fi

if [ $PERM_ISSUES -eq 0 ]; then
    echo -e "${GREEN}✓ File permissions OK${NC}"
else
    ((TOTAL_ISSUES++))
fi

# Check for exposed ports in docker-compose
echo "Checking for exposed ports..."
if grep -E "^\s*-\s*\".*:.*\"" docker-compose*.yml | grep -v "127.0.0.1"; then
    echo -e "${YELLOW}⚠ Ports exposed to all interfaces. Consider binding to 127.0.0.1${NC}"
    ((TOTAL_ISSUES++))
else
    echo -e "${GREEN}✓ Port bindings OK${NC}"
fi

################################################################################
# 6. YAML/JSON Linting
################################################################################

print_header "6. Configuration File Validation"

# Install yamllint if not present
if ! command_exists yamllint; then
    echo "Installing yamllint..."
    pip3 install yamllint --quiet || true
fi

if command_exists yamllint; then
    echo "Linting YAML files..."
    if yamllint -d relaxed . 2>/dev/null; then
        echo -e "${GREEN}✓ YAML syntax: Valid${NC}"
    else
        echo -e "${YELLOW}⚠ YAML syntax warnings${NC}"
    fi
else
    echo -e "${YELLOW}⚠ yamllint not available${NC}"
fi

################################################################################
# Summary
################################################################################

print_header "Security Scan Summary"

echo "Total Issues:    $TOTAL_ISSUES"
echo "Critical Issues: $CRITICAL_ISSUES"
echo "High Issues:     $HIGH_ISSUES"
echo ""

if [ $CRITICAL_ISSUES -gt 0 ]; then
    echo -e "${RED}✗ CRITICAL ISSUES DETECTED - Deployment blocked${NC}"
    echo ""
    echo "Action required:"
    echo "  1. Review and fix all critical issues above"
    echo "  2. Run this script again"
    echo "  3. Do not deploy until all critical issues are resolved"
    exit 1
elif [ $HIGH_ISSUES -gt 0 ]; then
    echo -e "${YELLOW}⚠ HIGH severity issues detected${NC}"
    echo ""
    echo "Recommended actions:"
    echo "  1. Review and fix high severity issues"
    echo "  2. Document any accepted risks"
    echo "  3. Consider delaying deployment until fixed"
    exit 1
elif [ $TOTAL_ISSUES -gt 0 ]; then
    echo -e "${YELLOW}⚠ Some issues detected${NC}"
    echo ""
    echo "Review the issues above and fix as appropriate."
    exit 0
else
    echo -e "${GREEN}✓ All security checks passed!${NC}"
    echo ""
    echo "Your code is ready for deployment 🎉"
    exit 0
fi
