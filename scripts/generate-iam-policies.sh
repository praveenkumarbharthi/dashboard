#!/bin/bash
# IAM Policy Generator for ECS Observability Platform
# This script generates the IAM policies needed for the monitoring stack

cat > iam-policy-ec2-observability-host.json << 'EOF'
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ECSDiscovery",
      "Effect": "Allow",
      "Action": [
        "ecs:ListClusters",
        "ecs:ListServices",
        "ecs:ListTasks",
        "ecs:DescribeClusters",
        "ecs:DescribeServices",
        "ecs:DescribeTasks",
        "ecs:DescribeTaskDefinition",
        "ecs:DescribeContainerInstances",
        "ec2:DescribeInstances",
        "ec2:DescribeTags"
      ],
      "Resource": "*"
    },
    {
      "Sid": "CloudWatchLogsRead",
      "Effect": "Allow",
      "Action": [
        "logs:DescribeLogGroups",
        "logs:DescribeLogStreams",
        "logs:GetLogEvents",
        "logs:FilterLogEvents"
      ],
      "Resource": "*"
    },
    {
      "Sid": "LokiS3Access",
      "Effect": "Allow",
      "Action": [
        "s3:ListBucket",
        "s3:GetObject",
        "s3:PutObject",
        "s3:DeleteObject"
      ],
      "Resource": [
        "arn:aws:s3:::YOUR-LOKI-BUCKET-NAME",
        "arn:aws:s3:::YOUR-LOKI-BUCKET-NAME/*"
      ]
    }
  ]
}
EOF

echo "✓ Created: iam-policy-ec2-observability-host.json"
echo ""
echo "To apply this policy:"
echo "1. Update YOUR-LOKI-BUCKET-NAME with your actual S3 bucket name"
echo "2. Create the policy:"
echo "   aws iam create-policy --policy-name ECSObservabilityHost --policy-document file://iam-policy-ec2-observability-host.json"
echo "3. Attach to your EC2 instance role:"
echo "   aws iam attach-role-policy --role-name YOUR-EC2-ROLE --policy-arn arn:aws:iam::ACCOUNT:policy/ECSObservabilityHost"
