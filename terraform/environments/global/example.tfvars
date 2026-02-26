# Copy this file to terraform.tfvars and fill in the values
# NEVER commit terraform.tfvars to version control

domain_name           = "yourdomain.com"
primary_alb_dns       = "dr-primary-alb-123456789.eu-west-1.elb.amazonaws.com"   # Output from primary
primary_alb_zone_id   = "Z32O12XQLNTSW2"                                          # Output from primary
secondary_alb_dns     = "dr-secondary-alb-987654321.eu-central-1.elb.amazonaws.com" # Output from secondary
secondary_alb_zone_id = "Z215JYRZR1TBD5"                                          # Output from secondary
alert_email           = "your-email@example.com"
