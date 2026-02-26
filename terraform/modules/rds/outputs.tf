output "cluster_id"        { value = aws_rds_cluster.this.id }
output "cluster_endpoint"  { value = aws_rds_cluster.this.endpoint; sensitive = true }
output "reader_endpoint"   { value = aws_rds_cluster.this.reader_endpoint; sensitive = true }
output "global_cluster_id" { value = var.is_primary ? aws_rds_global_cluster.this[0].id : var.global_cluster_id }
output "security_group_id" { value = aws_security_group.rds.id }
