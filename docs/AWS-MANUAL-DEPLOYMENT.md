# AWS Manual Deployment Guide - Observability Dashboard

This guide walks you through deploying the observability stack manually using the AWS Console for full control over the deployment process.

## Prerequisites

- AWS Account with appropriate permissions
- GitHub repository access (for code deployment)
- SSH client on your local machine

---

## Phase 1: Create EC2 Key Pair

### Steps:
1. **Navigate to EC2 Console**
   - Go to AWS Console → Services → EC2
   - Region: Select your preferred region (e.g., `us-east-1`)

2. **Create Key Pair**
   - Left sidebar → Network & Security → **Key Pairs**
   - Click **Create key pair**
   - **Name**: `observability-key`
   - **Key pair type**: RSA
   - **Private key file format**: `.pem` (for Mac/Linux) or `.ppk` (for Windows/PuTTY)
   - Click **Create key pair**
   - **Save the downloaded file** to `~/.ssh/observability-key.pem`
   - Set permissions: `chmod 400 ~/.ssh/observability-key.pem`

---

## Phase 2: Create Security Groups

### 2.1: Create Observability Host Security Group

1. **Navigate to Security Groups**
   - EC2 Console → Network & Security → **Security Groups**
   - Click **Create security group**

2. **Basic Details**
   - **Security group name**: `observability-host-sg`
   - **Description**: `Security group for observability EC2 host`
   - **VPC**: Select your default VPC or create a new one

3. **Inbound Rules** (Click **Add rule** for each)
   
   | Type | Protocol | Port Range | Source | Description |
   |------|----------|------------|--------|-------------|
   | HTTP | TCP | 80 | 0.0.0.0/0 | Grafana web interface |
   | SSH | TCP | 22 | Your IP/32 | SSH access (restrict to your IP) |
   | Custom TCP | TCP | 5001 | 0.0.0.0/0 | Sample app metrics |
   | Custom TCP | TCP | 9093 | 0.0.0.0/0 | Alertmanager UI |

4. **Outbound Rules**
   
   | Type | Protocol | Port Range | Destination | Description |
   |------|----------|------------|-------------|-------------|
   | HTTPS | TCP | 443 | 0.0.0.0/0 | Package downloads |
   | HTTP | TCP | 80 | 0.0.0.0/0 | Package downloads |
   | DNS (UDP) | UDP | 53 | 0.0.0.0/0 | DNS resolution |

5. Click **Create security group**

### 2.2: Create ECS Tasks Security Group

1. **Create another security group**
   - **Name**: `ecs-tasks-sg`
   - **Description**: `Security group for ECS tasks`
   - **VPC**: Same VPC as above

2. **Inbound Rules**
   
   | Type | Protocol | Port Range | Source | Description |
   |------|----------|------------|--------|-------------|
   | HTTP | TCP | 80 | VPC CIDR (e.g., 172.31.0.0/16) | Internal traffic |

3. **Outbound Rules**
   
   | Type | Protocol | Port Range | Destination | Description |
   |------|----------|------------|-------------|-------------|
   | HTTPS | TCP | 443 | 0.0.0.0/0 | External API calls |
   | HTTP | TCP | 80 | 0.0.0.0/0 | External API calls |

4. Click **Create security group**

---

## Phase 3: Create IAM Roles

### 3.1: ECS Task Execution Role

1. **Navigate to IAM Console**
   - AWS Console → Services → **IAM**
   - Left sidebar → **Roles** → Click **Create role**

2. **Select Trusted Entity**
   - **Trusted entity type**: AWS service
   - **Use case**: Elastic Container Service → **Elastic Container Service Task**
   - Click **Next**

3. **Add Permissions**
   - Search and select: `AmazonECSTaskExecutionRolePolicy`
   - Click **Next**

4. **Name and Create**
   - **Role name**: `ecs-monitoring-cluster-task-execution-role`
   - **Description**: `Allows ECS tasks to call AWS services`
   - Click **Create role**

---

## Phase 4: Create KMS Key for CloudWatch Logs

1. **Navigate to KMS Console**
   - AWS Console → Services → **Key Management Service (KMS)**
   - Click **Create a key**

2. **Configure Key**
   - **Key type**: Symmetric
   - **Key usage**: Encrypt and decrypt
   - Click **Next**

3. **Add Labels**
   - **Alias**: `ecs-monitoring-cluster-cloudwatch-logs`
   - **Description**: `KMS key for CloudWatch Logs encryption`
   - **Tags**: 
     - Key: `Name`, Value: `ecs-monitoring-cluster-cloudwatch-logs-key`
     - Key: `Environment`, Value: `production`
   - Click **Next**

4. **Define Key Administrative Permissions**
   - Select your IAM user/role
   - Click **Next**

5. **Define Key Usage Permissions**
   - Select the same user/role
   - Add CloudWatch Logs service principal:
     - Click **Add** under "Other AWS accounts"
     - Enter: `logs.us-east-1.amazonaws.com` (adjust region as needed)
   - Click **Next**

6. **Review and Create**
   - Review the key policy (should allow CloudWatch Logs access)
   - Click **Finish**
   - **Note the Key ID** for later use

---

## Phase 5: Create CloudWatch Log Group

1. **Navigate to CloudWatch Console**
   - AWS Console → Services → **CloudWatch**
   - Left sidebar → Logs → **Log groups**
   - Click **Create log group**

2. **Configure Log Group**
   - **Log group name**: `/ecs/ecs-monitoring-cluster`
   - **KMS key ARN**: Select the key created in Phase 4
   - **Retention setting**: 30 days
   - Click **Create**

---

## Phase 6: Create ECS Cluster

1. **Navigate to ECS Console**
   - AWS Console → Services → **Elastic Container Service**
   - Click **Create Cluster**

2. **Cluster Configuration**
   - **Cluster name**: `ecs-monitoring-cluster`
   - **Infrastructure**: AWS Fargate (serverless)
   - **Monitoring**: Enable Container Insights
   - **Tags**:
     - Key: `Name`, Value: `ecs-monitoring-cluster`

3. Click **Create**

---

## Phase 7: Create ECS Task Definition

1. **In ECS Console**
   - Left sidebar → **Task Definitions**
   - Click **Create new task definition** → **Create new task definition**

2. **Task Definition Configuration**
   - **Task definition family**: `ecs-monitoring-cluster-sample-service`
   - **Launch type**: AWS Fargate
   - **Operating system/Architecture**: Linux/X86_64
   - **Task size**:
     - **CPU**: 0.25 vCPU
     - **Memory**: 0.5 GB
   - **Task execution role**: Select `ecs-monitoring-cluster-task-execution-role`

3. **Container - 1 Configuration**
   - **Container name**: `sample-service`
   - **Image URI**: `nginx:latest`
   - **Port mappings**: 
     - Container port: `80`
     - Protocol: TCP
     - App protocol: HTTP
   
4. **Logging**
   - **Log configuration**: 
     - Log driver: `awslogs`
     - awslogs-group: `/ecs/ecs-monitoring-cluster`
     - awslogs-region: `us-east-1` (your region)
     - awslogs-stream-prefix: `sample-service`

5. Click **Create**

---

## Phase 8: Create ECS Service

1. **In ECS Console**
   - Clusters → Click on `ecs-monitoring-cluster`
   - **Services** tab → Click **Create**

2. **Environment**
   - **Compute options**: Launch type
   - **Launch type**: FARGATE

3. **Deployment Configuration**
   - **Application type**: Service
   - **Task definition**: 
     - Family: `ecs-monitoring-cluster-sample-service`
     - Revision: Latest
   - **Service name**: `sample-service`
   - **Desired tasks**: 1

4. **Networking**
   - **VPC**: Select your VPC
   - **Subnets**: Select at least 2 subnets in different AZs
   - **Security group**: Select `ecs-tasks-sg`
   - **Public IP**: ENABLED (for pulling container images)

5. **Load Balancing** (Optional)
   - Skip for now or configure ALB if needed

6. Click **Create**

---

## Phase 9: Launch EC2 Instance for Observability

### 9.1: Launch Instance

1. **Navigate to EC2 Console**
   - AWS Console → Services → **EC2**
   - Click **Launch instance**

2. **Name and Tags**
   - **Name**: `ecs-monitoring-cluster-observability-host`

3. **Application and OS Images (AMI)**
   - **Quick Start**: Amazon Linux
   - **Amazon Machine Image (AMI)**: Amazon Linux 2023 AMI (latest)
   - **Architecture**: 64-bit (x86)

4. **Instance Type**
   - **Instance type**: `t3.small` (2 vCPU, 2 GiB RAM)

5. **Key Pair**
   - Select: `observability-key` (created in Phase 1)

6. **Network Settings**
   - **VPC**: Select your VPC
   - **Subnet**: Select a public subnet
   - **Auto-assign public IP**: Enable
   - **Firewall (security groups)**: Select `observability-host-sg`

7. **Configure Storage**
   - **Volume type**: gp3
   - **Size**: 30 GiB
   - **Encryption**: Encrypted
   - **Delete on termination**: Yes

8. **Advanced Details**
   - **IAM instance profile**: None (not required)
   - **Termination protection**: Enable
   - **Metadata version**: V2 only (IMDSv2)
   - **User data** (paste the following):

```bash
#!/bin/bash
set -euxo pipefail

# Update system
yum update -y

# Install Docker
amazon-linux-extras install docker -y || yum install -y docker
systemctl enable docker
systemctl start docker

# Add ec2-user to docker group
usermod -aG docker ec2-user

# Install Docker Compose
curl -fsSL https://github.com/docker/compose/releases/download/v2.27.0/docker-compose-linux-x86_64 -o /usr/local/bin/docker-compose
chmod +x /usr/local/bin/docker-compose

# Install Git
yum install -y git

# Create observability directory
mkdir -p /opt/observability
chown -R ec2-user:ec2-user /opt/observability

# Log completion
echo "User data script completed successfully" > /var/log/user-data-complete.log
```

9. Click **Launch instance**

10. **Wait for Instance to Initialize**
    - Go to Instances list
    - Wait for **Status check** to show "2/2 checks passed" (about 3-5 minutes)
    - **Note the Public IPv4 address**

### 9.2: Configure Instance

1. **SSH into the instance**
   ```bash
   ssh -i ~/.ssh/observability-key.pem ec2-user@<PUBLIC-IP>
   ```

2. **Clone your repository**
   ```bash
   cd /opt/observability
   
   # Option 1: Using HTTPS (you'll need a personal access token)
   git clone https://github.com/praveenkumarbharthi/dashboard.git .
   
   # Option 2: Using SSH (requires SSH key in GitHub)
   git clone git@github.com:praveenkumarbharthi/dashboard.git .
   
   # Option 3: Upload files manually
   # From your local machine:
   # scp -i ~/.ssh/observability-key.pem -r /Users/praveenkumar/dashboard/* ec2-user@<PUBLIC-IP>:/opt/observability/
   ```

3. **Start the observability stack**
   ```bash
   cd /opt/observability
   docker-compose -f docker-compose.prod.yml up -d
   ```

4. **Verify services are running**
   ```bash
   docker-compose -f docker-compose.prod.yml ps
   ```

5. **Check logs if needed**
   ```bash
   docker-compose -f docker-compose.prod.yml logs -f
   ```

---

## Phase 10: Access Grafana

1. **Open Grafana in your browser**
   - URL: `http://<PUBLIC-IP>`
   - Login: `admin` / `admin`

2. **Verify Data Sources**
   - Navigate to: Configuration (⚙️) → Data sources
   - You should see:
     - ✅ Prometheus
     - ✅ Loki
     - ✅ Jaeger

3. **Access Sample App**
   - URL: `http://<PUBLIC-IP>:5001`
   - Metrics: `http://<PUBLIC-IP>:5001/metrics`

4. **Access Alertmanager**
   - URL: `http://<PUBLIC-IP>:9093`

---

## Phase 11: Generate Sample Data

1. **SSH into EC2 instance**
   ```bash
   ssh -i ~/.ssh/observability-key.pem ec2-user@<PUBLIC-IP>
   ```

2. **Generate traffic**
   ```bash
   # Generate 100 requests
   for i in {1..100}; do
     curl -s http://localhost:5000/ > /dev/null
     curl -s http://localhost:5000/api/data > /dev/null
     curl -s http://localhost:5000/slow > /dev/null
     sleep 0.5
   done
   ```

3. **In Grafana**
   - Navigate to **Explore**
   - Select **Prometheus** datasource
   - Try queries:
     ```promql
     up
     request_count_total
     http_request_duration_seconds
     ```

---

## Phase 12: Configure CloudWatch (Optional)

### 12.1: Send Logs to CloudWatch

1. **Create additional IAM role for EC2**
   - IAM Console → Roles → Create role
   - Trusted entity: EC2
   - Permissions: `CloudWatchAgentServerPolicy`
   - Name: `EC2-CloudWatch-Role`

2. **Attach role to EC2 instance**
   - EC2 Console → Select instance
   - Actions → Security → Modify IAM role
   - Select `EC2-CloudWatch-Role`

3. **Install CloudWatch Agent** (SSH into instance)
   ```bash
   sudo yum install -y amazon-cloudwatch-agent
   ```

4. **Configure agent**
   ```bash
   sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-config-wizard
   ```

### 12.2: View ECS Service Logs

1. **CloudWatch Console**
   - Logs → Log groups → `/ecs/ecs-monitoring-cluster`
   - Click on log stream for `sample-service`
   - View container logs

---

## Cost Optimization Tips

### For Development/Testing:
1. **Use t3.micro instead of t3.small** for EC2 (~$7/month vs ~$15/month)
2. **Stop EC2 instance when not in use**
   - EC2 Console → Select instance → Instance state → Stop
3. **Delete ECS service** when not testing
4. **Use CloudWatch Logs retention**: 7 days instead of 30 days

### For Production:
1. **Use Reserved Instances** or **Savings Plans** for EC2 (up to 72% savings)
2. **Enable ECS Service Auto Scaling**
3. **Use CloudWatch Logs Insights** instead of exporting logs
4. **Set up CloudWatch Alarms** for cost monitoring

---

## Troubleshooting

### EC2 Instance Won't Start
- **Check Status Checks**: EC2 Console → Instances → Select instance → Status checks
- **Review System Log**: Actions → Monitor and troubleshoot → Get system log
- **Check User Data**: Verify script completed: `cat /var/log/user-data-complete.log`

### Can't SSH into EC2
- **Verify security group**: Check SSH rule allows your IP
- **Check key permissions**: `chmod 400 ~/.ssh/observability-key.pem`
- **Verify public IP**: Instance may have been stopped and got new IP

### Grafana Not Accessible
- **Check security group**: Verify HTTP (80) is open
- **Verify Docker**: SSH in and run `docker ps`
- **Check logs**: `docker logs observability-grafana-1`

### No Data in Grafana
- **Check Prometheus targets**: Explore → Prometheus → Query: `up`
- **Verify sample app**: `curl http://localhost:5000/metrics`
- **Check network**: Ensure containers can communicate

### ECS Task Not Starting
- **Check task logs**: ECS Console → Cluster → Tasks → Select task → Logs
- **Verify IAM role**: Task execution role must exist
- **Check security group**: Must allow outbound HTTPS for image pull
- **Verify subnets**: Must have public IP auto-assignment or NAT gateway

---

## Security Best Practices

### ✅ Implemented:
- [x] EC2 termination protection enabled
- [x] Root volume encryption enabled
- [x] IMDSv2 enforcement
- [x] CloudWatch Logs KMS encryption
- [x] Security groups with restricted rules
- [x] SSH access limited to your IP

### 🔒 Additional Recommendations:
1. **Use AWS Systems Manager Session Manager** instead of SSH
2. **Enable VPC Flow Logs** for network monitoring
3. **Set up AWS Config** for compliance monitoring
4. **Enable GuardDuty** for threat detection
5. **Use AWS Secrets Manager** for sensitive data
6. **Enable CloudTrail** for audit logging
7. **Set up AWS Backup** for EC2 snapshots

---

## Cleanup (When Done Testing)

### Delete Resources (in this order):

1. **ECS Service**
   - ECS Console → Cluster → Services → Select service → Delete

2. **ECS Task Definition**
   - Task Definitions → Select → Actions → Deregister

3. **ECS Cluster**
   - Clusters → Select → Delete cluster

4. **EC2 Instance**
   - EC2 Console → Instances → Select → Instance state → Terminate
   - ⚠️ First disable termination protection: Actions → Instance settings → Change termination protection

5. **CloudWatch Log Group**
   - CloudWatch → Log groups → Select → Delete

6. **KMS Key**
   - KMS Console → Customer managed keys → Select → Schedule key deletion (7-30 days)

7. **Security Groups**
   - EC2 Console → Security Groups → Select → Actions → Delete

8. **IAM Roles**
   - IAM Console → Roles → Select → Delete

9. **Key Pair**
   - EC2 Console → Key Pairs → Select → Delete
   - Delete local file: `rm ~/.ssh/observability-key.pem`

---

## Next Steps

1. ✅ **Set up monitoring dashboards** in Grafana
2. ✅ **Configure alerting rules** in Prometheus
3. ✅ **Set up log aggregation** with Loki
4. ✅ **Enable distributed tracing** with Jaeger
5. 📊 **Create custom dashboards** for your applications
6. 🔔 **Configure notification channels** (Slack, PagerDuty, etc.)
7. 🚀 **Deploy your own applications** to ECS
8. 📈 **Set up SLOs and SLIs** for reliability monitoring

---

## Support & Resources

- **AWS Documentation**: https://docs.aws.amazon.com/
- **Grafana Docs**: https://grafana.com/docs/
- **Prometheus Docs**: https://prometheus.io/docs/
- **Docker Compose**: https://docs.docker.com/compose/
- **Your Repository**: https://github.com/praveenkumarbharthi/dashboard

---

**Created**: November 19, 2025  
**Version**: 1.0  
**Author**: Deployment Automation Team
