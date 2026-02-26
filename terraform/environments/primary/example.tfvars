# Copy this file to terraform.tfvars and fill in the values
# NEVER commit terraform.tfvars to version control

primary_region              = "eu-west-1"
acm_certificate_arn_primary = "arn:aws:acm:eu-west-1:123456789012:certificate/your-cert-id"
app_ami_id                  = "ami-0abcdef1234567890"
alert_email                 = "your-email@example.com"
