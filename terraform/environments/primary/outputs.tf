output "vpc_id" {
  description = "Primary VPC ID"
  value       = module.vpc_primary.vpc_id
}

output "alb_dns_name" {
  description = "Primary ALB DNS name"
  value       = module.alb_primary.dns_name
}

output "alb_zone_id" {
  description = "Primary ALB hosted zone ID (for Route 53)"
  value       = module.alb_primary.zone_id
}

output "rds_cluster_endpoint" {
  description = "Primary RDS cluster writer endpoint"
  value       = module.rds_primary.cluster_endpoint
  sensitive   = true
}

output "rds_global_cluster_id" {
  description = "RDS Global Cluster ID (used by secondary)"
  value       = module.rds_primary.global_cluster_id
}

output "sns_topic_arn" {
  description = "SNS topic ARN for DR alerts"
  value       = aws_sns_topic.dr_alerts.arn
}
