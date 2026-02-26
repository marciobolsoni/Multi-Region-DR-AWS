###############################################################################
# MODULE: RDS Aurora Global Database
###############################################################################

resource "aws_rds_global_cluster" "this" {
  count                     = var.is_primary ? 1 : 0
  global_cluster_identifier = var.global_cluster_id
  engine                    = var.engine
  engine_version            = var.engine_version
  database_name             = "appdb"
  storage_encrypted         = true
  deletion_protection       = var.deletion_protection
}

resource "aws_security_group" "rds" {
  name        = "${var.identifier}-rds-sg"
  description = "RDS Aurora security group"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [var.app_sg_id]
    description     = "PostgreSQL from application tier"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.identifier}-rds-sg" }
}

resource "aws_rds_cluster" "this" {
  cluster_identifier        = var.identifier
  engine                    = var.engine
  engine_version            = var.engine_version
  global_cluster_identifier = var.is_primary ? aws_rds_global_cluster.this[0].id : var.global_cluster_id
  db_subnet_group_name      = var.db_subnet_group_name
  vpc_security_group_ids    = [aws_security_group.rds.id]
  backup_retention_period   = var.backup_retention_period
  preferred_backup_window   = "02:00-03:00"
  preferred_maintenance_window = "sun:04:00-sun:05:00"
  storage_encrypted         = var.storage_encrypted
  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = false
  final_snapshot_identifier = "${var.identifier}-final-snapshot"

  lifecycle {
    ignore_changes = [replication_source_identifier]
  }
}

resource "aws_rds_cluster_instance" "this" {
  count                = var.is_primary ? 2 : 1
  identifier           = "${var.identifier}-instance-${count.index + 1}"
  cluster_identifier   = aws_rds_cluster.this.id
  instance_class       = var.instance_class
  engine               = var.engine
  engine_version       = var.engine_version
  publicly_accessible  = false
  monitoring_interval  = 60
  monitoring_role_arn  = aws_iam_role.rds_monitoring.arn

  tags = {
    Name = "${var.identifier}-instance-${count.index + 1}"
    Role = count.index == 0 ? "writer" : "reader"
  }
}

resource "aws_iam_role" "rds_monitoring" {
  name = "${var.identifier}-rds-monitoring-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "monitoring.rds.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "rds_monitoring" {
  role       = aws_iam_role.rds_monitoring.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}
