output "primary_health_check_id" {
  description = "Route 53 primary health check ID"
  value       = aws_route53_health_check.primary.id
}

output "secondary_health_check_id" {
  description = "Route 53 secondary health check ID"
  value       = aws_route53_health_check.secondary.id
}

output "app_dns_name" {
  description = "Application DNS name managed by Route 53 failover"
  value       = "app.${var.domain_name}"
}
