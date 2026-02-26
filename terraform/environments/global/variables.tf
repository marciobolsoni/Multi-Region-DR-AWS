variable "domain_name" {
  description = "Root domain name (e.g. marciobolsoni.cloud)"
  type        = string
}

variable "primary_alb_dns" {
  description = "Primary ALB DNS name (output from primary environment)"
  type        = string
}

variable "primary_alb_zone_id" {
  description = "Primary ALB hosted zone ID (output from primary environment)"
  type        = string
}

variable "secondary_alb_dns" {
  description = "Secondary ALB DNS name (output from secondary environment)"
  type        = string
}

variable "secondary_alb_zone_id" {
  description = "Secondary ALB hosted zone ID (output from secondary environment)"
  type        = string
}

variable "alert_email" {
  description = "Email address to receive global DR alerts"
  type        = string
}
