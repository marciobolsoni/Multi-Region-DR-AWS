variable "secondary_region" {
  description = "AWS secondary (DR) region"
  type        = string
  default     = "eu-central-1"
}

variable "acm_certificate_arn_secondary" {
  description = "ACM certificate ARN for the secondary ALB HTTPS listener"
  type        = string
}

variable "app_ami_id" {
  description = "AMI ID for the application EC2 instances (secondary region)"
  type        = string
}

variable "global_cluster_id" {
  description = "RDS Global Cluster ID created in the primary region"
  type        = string
}

variable "route53_health_check_id" {
  description = "Route 53 health check ID monitoring the primary region"
  type        = string
}

variable "alert_email" {
  description = "Email address to receive DR alerts"
  type        = string
}
