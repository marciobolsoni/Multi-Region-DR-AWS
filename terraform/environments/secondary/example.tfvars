# Copy this file to terraform.tfvars and fill in the values
# NEVER commit terraform.tfvars to version control

secondary_region                = "eu-central-1"
acm_certificate_arn_secondary   = "arn:aws:acm:eu-central-1:123456789012:certificate/your-cert-id"
app_ami_id                      = "ami-0abcdef1234567890"
global_cluster_id               = "dr-global-cluster"   # Output from primary environment
route53_health_check_id         = "abc12345-1234-1234-1234-abcdef123456"  # Output from global environment
alert_email                     = "your-email@example.com"
