# AWS Secrets Manager Integration

This module provides deep integration with AWS Secrets Manager for secure credential management across all observability components.

---

## Secrets Structure

### 1. Grafana Admin Credentials

```json
{
  "secretName": "observability/grafana/admin",
  "secretValue": {
    "username": "admin",
    "password": "GENERATED_RANDOM_PASSWORD",
    "api_key": "GENERATED_API_KEY"
  }
}
```

### 2. Alertmanager Notification Credentials

```json
{
  "secretName": "observability/alertmanager/notifications",
  "secretValue": {
    "slack_webhook_url": "https://hooks.slack.com/services/YOUR/WEBHOOK/URL",
    "pagerduty_service_key": "YOUR_PAGERDUTY_KEY",
    "smtp_password": "YOUR_SMTP_PASSWORD",
    "opsgenie_api_key": "YOUR_OPSGENIE_KEY"
  }
}
```

### 3. Database Credentials (for Grafana)

```json
{
  "secretName": "observability/grafana/database",
  "secretValue": {
    "host": "grafana-db.xxxx.us-east-1.rds.amazonaws.com",
    "port": "5432",
    "database": "grafana",
    "username": "grafana_admin",
    "password": "GENERATED_DB_PASSWORD"
  }
}
```

### 4. OAuth/LDAP Configuration

```json
{
  "secretName": "observability/grafana/oauth",
  "secretValue": {
    "client_id": "YOUR_OAUTH_CLIENT_ID",
    "client_secret": "YOUR_OAUTH_CLIENT_SECRET",
    "ldap_bind_password": "YOUR_LDAP_BIND_PASSWORD"
  }
}
```

---

## Terraform Configuration

```hcl
# terraform/modules/secrets/main.tf

resource "random_password" "grafana_admin" {
  length  = 32
  special = true
}

resource "aws_secretsmanager_secret" "grafana_admin" {
  name                    = "${var.project_name}/grafana/admin"
  description             = "Grafana admin credentials"
  recovery_window_in_days = 30

  tags = {
    Name        = "${var.project_name}-grafana-admin"
    Environment = var.environment
  }
}

resource "aws_secretsmanager_secret_version" "grafana_admin" {
  secret_id = aws_secretsmanager_secret.grafana_admin.id
  secret_string = jsonencode({
    username = "admin"
    password = random_password.grafana_admin.result
  })
}

resource "aws_secretsmanager_secret" "alertmanager_notifications" {
  name                    = "${var.project_name}/alertmanager/notifications"
  description             = "Alertmanager notification credentials"
  recovery_window_in_days = 30

  tags = {
    Name        = "${var.project_name}-alertmanager-notifications"
    Environment = var.environment
  }
}

# Note: You must manually populate this secret with actual values
resource "aws_secretsmanager_secret_version" "alertmanager_notifications" {
  secret_id = aws_secretsmanager_secret.alertmanager_notifications.id
  secret_string = jsonencode({
    slack_webhook_url     = "https://hooks.slack.com/services/CHANGEME"
    pagerduty_service_key = "CHANGEME"
    smtp_password         = "CHANGEME"
  })

  lifecycle {
    ignore_changes = [secret_string]  # Allow manual updates
  }
}
```

---

## IAM Policy for Secrets Access

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ReadObservabilitySecrets",
      "Effect": "Allow",
      "Action": [
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret"
      ],
      "Resource": [
        "arn:aws:secretsmanager:us-east-1:ACCOUNT_ID:secret:observability/*"
      ]
    },
    {
      "Sid": "DecryptSecrets",
      "Effect": "Allow",
      "Action": [
        "kms:Decrypt",
        "kms:DescribeKey"
      ],
      "Resource": "arn:aws:kms:us-east-1:ACCOUNT_ID:key/KEY_ID"
    }
  ]
}
```

---

## Docker Compose Integration

Update `docker-compose.prod.yml` to use secrets:

```yaml
version: '3.8'

services:
  grafana:
    image: grafana/grafana:latest
    environment:
      # Use environment variables populated from Secrets Manager
      - GF_SECURITY_ADMIN_USER=${GRAFANA_ADMIN_USER}
      - GF_SECURITY_ADMIN_PASSWORD=${GRAFANA_ADMIN_PASSWORD}
      - GF_DATABASE_TYPE=postgres
      - GF_DATABASE_HOST=${GRAFANA_DB_HOST}
      - GF_DATABASE_NAME=${GRAFANA_DB_NAME}
      - GF_DATABASE_USER=${GRAFANA_DB_USER}
      - GF_DATABASE_PASSWORD=${GRAFANA_DB_PASSWORD}
      - GF_AUTH_GENERIC_OAUTH_ENABLED=true
      - GF_AUTH_GENERIC_OAUTH_CLIENT_ID=${OAUTH_CLIENT_ID}
      - GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET=${OAUTH_CLIENT_SECRET}
    volumes:
      - grafana-data:/var/lib/grafana
      - ./grafana/provisioning:/etc/grafana/provisioning
    ports:
      - "3000:3000"
    restart: unless-stopped

  alertmanager:
    image: prom/alertmanager:latest
    volumes:
      - ./alertmanager:/etc/alertmanager
      - alertmanager-data:/alertmanager
    command:
      - '--config.file=/etc/alertmanager/alertmanager.yml'
      - '--storage.path=/alertmanager'
    environment:
      # Secrets for notification channels
      - SLACK_WEBHOOK_URL=${SLACK_WEBHOOK_URL}
      - PAGERDUTY_SERVICE_KEY=${PAGERDUTY_SERVICE_KEY}
      - SMTP_PASSWORD=${SMTP_PASSWORD}
    ports:
      - "9093:9093"
    restart: unless-stopped

volumes:
  grafana-data:
  alertmanager-data:
```

---

## User Data Script (EC2 Bootstrap)

Update EC2 user data to fetch secrets on startup:

```bash
#!/bin/bash
set -e

# Install AWS CLI and jq
yum install -y aws-cli jq

# Fetch secrets from Secrets Manager
REGION="us-east-1"

# Grafana credentials
GRAFANA_SECRET=$(aws secretsmanager get-secret-value \
  --region $REGION \
  --secret-id observability/grafana/admin \
  --query SecretString \
  --output text)

export GRAFANA_ADMIN_USER=$(echo $GRAFANA_SECRET | jq -r '.username')
export GRAFANA_ADMIN_PASSWORD=$(echo $GRAFANA_SECRET | jq -r '.password')

# Database credentials
DB_SECRET=$(aws secretsmanager get-secret-value \
  --region $REGION \
  --secret-id observability/grafana/database \
  --query SecretString \
  --output text)

export GRAFANA_DB_HOST=$(echo $DB_SECRET | jq -r '.host')
export GRAFANA_DB_NAME=$(echo $DB_SECRET | jq -r '.database')
export GRAFANA_DB_USER=$(echo $DB_SECRET | jq -r '.username')
export GRAFANA_DB_PASSWORD=$(echo $DB_SECRET | jq -r '.password')

# Alertmanager credentials
ALERT_SECRET=$(aws secretsmanager get-secret-value \
  --region $REGION \
  --secret-id observability/alertmanager/notifications \
  --query SecretString \
  --output text)

export SLACK_WEBHOOK_URL=$(echo $ALERT_SECRET | jq -r '.slack_webhook_url')
export PAGERDUTY_SERVICE_KEY=$(echo $ALERT_SECRET | jq -r '.pagerduty_service_key')
export SMTP_PASSWORD=$(echo $ALERT_SECRET | jq -r '.smtp_password')

# OAuth credentials
OAUTH_SECRET=$(aws secretsmanager get-secret-value \
  --region $REGION \
  --secret-id observability/grafana/oauth \
  --query SecretString \
  --output text)

export OAUTH_CLIENT_ID=$(echo $OAUTH_SECRET | jq -r '.client_id')
export OAUTH_CLIENT_SECRET=$(echo $OAUTH_SECRET | jq -r '.client_secret')

# Write to environment file for Docker Compose
cat > /opt/observability/.env << EOF
GRAFANA_ADMIN_USER=$GRAFANA_ADMIN_USER
GRAFANA_ADMIN_PASSWORD=$GRAFANA_ADMIN_PASSWORD
GRAFANA_DB_HOST=$GRAFANA_DB_HOST
GRAFANA_DB_NAME=$GRAFANA_DB_NAME
GRAFANA_DB_USER=$GRAFANA_DB_USER
GRAFANA_DB_PASSWORD=$GRAFANA_DB_PASSWORD
SLACK_WEBHOOK_URL=$SLACK_WEBHOOK_URL
PAGERDUTY_SERVICE_KEY=$PAGERDUTY_SERVICE_KEY
SMTP_PASSWORD=$SMTP_PASSWORD
OAUTH_CLIENT_ID=$OAUTH_CLIENT_ID
OAUTH_CLIENT_SECRET=$OAUTH_CLIENT_SECRET
EOF

# Start Docker Compose with environment file
cd /opt/observability
docker-compose --env-file .env -f docker-compose.prod.yml up -d
```

---

## Rotation Strategy

### Automatic Secret Rotation

```hcl
resource "aws_secretsmanager_secret_rotation" "grafana_admin" {
  secret_id           = aws_secretsmanager_secret.grafana_admin.id
  rotation_lambda_arn = aws_lambda_function.rotate_grafana_password.arn

  rotation_rules {
    automatically_after_days = 30
  }
}
```

### Manual Rotation Commands

```bash
# Rotate Grafana admin password
aws secretsmanager rotate-secret \
  --secret-id observability/grafana/admin \
  --region us-east-1

# Update Slack webhook
aws secretsmanager update-secret \
  --secret-id observability/alertmanager/notifications \
  --region us-east-1 \
  --secret-string '{"slack_webhook_url":"NEW_URL","pagerduty_service_key":"KEY","smtp_password":"PASS"}'

# Trigger EC2 instance restart to pick up new secrets
aws ec2 reboot-instances \
  --instance-ids i-1234567890abcdef0 \
  --region us-east-1
```

---

## Secret Versioning

Secrets Manager maintains version history:

```bash
# List all versions
aws secretsmanager list-secret-version-ids \
  --secret-id observability/grafana/admin

# Get specific version
aws secretsmanager get-secret-value \
  --secret-id observability/grafana/admin \
  --version-id <version-id>

# Rollback to previous version
aws secretsmanager update-secret-version-stage \
  --secret-id observability/grafana/admin \
  --version-stage AWSCURRENT \
  --move-to-version-id <previous-version-id>
```

---

## Security Best Practices

1. **Encryption**: All secrets encrypted with AWS KMS
2. **Least Privilege**: IAM roles grant minimum required permissions
3. **Audit Logging**: CloudTrail logs all secret access
4. **Rotation**: Automatic rotation every 30 days
5. **Versioning**: Previous versions retained for rollback
6. **VPC Endpoints**: Access via PrivateLink (no internet)
7. **Resource Policies**: Restrict access to specific services
8. **Tags**: Consistent tagging for cost allocation

---

## Cost Optimization

- Secrets Manager: $0.40/secret/month + $0.05 per 10,000 API calls
- Estimated monthly cost for 4 secrets: ~$2/month
- Use CloudWatch Logs Insights to audit excessive API calls

---

## Monitoring & Alerting

```yaml
# Prometheus alert for failed secret retrievals
groups:
  - name: secrets_manager
    rules:
      - alert: SecretRetrievalFailure
        expr: |
          increase(aws_secretsmanager_get_secret_value_errors[5m]) > 0
        for: 5m
        labels:
          severity: critical
        annotations:
          summary: "Failed to retrieve secrets from Secrets Manager"
          description: "EC2 instance unable to access required secrets"
```

---

## References

- [AWS Secrets Manager Documentation](https://docs.aws.amazon.com/secretsmanager/)
- [Grafana Environment Variables](https://grafana.com/docs/grafana/latest/setup-grafana/configure-grafana/)
- [Alertmanager Configuration](https://prometheus.io/docs/alerting/latest/configuration/)
