variable "primary_region" {
  description = "AWS primary region"
  type        = string
  default     = "eu-west-1"
}

variable "acm_certificate_arn_primary" {
  description = "ACM certificate ARN for the primary ALB HTTPS listener"
  type        = string
}

variable "app_ami_id" {
  description = "AMI ID for the application EC2 instances"
  type        = string
}

variable "alert_email" {
  description = "Email address to receive DR alerts"
  type        = string
}
