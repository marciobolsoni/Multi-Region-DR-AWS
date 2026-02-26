###############################################################################
# Multi-Region DR Strategy — PRIMARY REGION (eu-west-1 / Ireland)
# Author : Marcio Bolsoni
# Portfolio: https://marciobolsoni.cloud
###############################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket         = "marcio-dr-tfstate-primary"
    key            = "primary/terraform.tfstate"
    region         = "eu-west-1"
    dynamodb_table = "terraform-lock"
    encrypt        = true
  }
}

provider "aws" {
  region = var.primary_region
  default_tags {
    tags = {
      Project     = "multi-region-dr"
      Environment = "production"
      ManagedBy   = "terraform"
      Owner       = "marcio-bolsoni"
    }
  }
}

###############################################################################
# VPC — Primary
###############################################################################
module "vpc_primary" {
  source = "../../modules/vpc"

  name               = "dr-primary"
  cidr               = "10.0.0.0/16"
  azs                = ["eu-west-1a", "eu-west-1b", "eu-west-1c"]
  public_subnets     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  private_subnets    = ["10.0.11.0/24", "10.0.12.0/24", "10.0.13.0/24"]
  database_subnets   = ["10.0.21.0/24", "10.0.22.0/24", "10.0.23.0/24"]
  enable_nat_gateway = true
  single_nat_gateway = false
}

###############################################################################
# ALB — Primary
###############################################################################
module "alb_primary" {
  source = "../../modules/alb"

  name            = "dr-primary-alb"
  vpc_id          = module.vpc_primary.vpc_id
  public_subnets  = module.vpc_primary.public_subnet_ids
  certificate_arn = var.acm_certificate_arn_primary
  health_check_path = "/health"
}

###############################################################################
# EC2 / Auto Scaling — Primary
###############################################################################
module "ec2_primary" {
  source = "../../modules/ec2"

  name              = "dr-primary-app"
  vpc_id            = module.vpc_primary.vpc_id
  private_subnets   = module.vpc_primary.private_subnet_ids
  alb_sg_id         = module.alb_primary.security_group_id
  target_group_arn  = module.alb_primary.target_group_arn
  instance_type     = "t3.medium"
  min_size          = 2
  max_size          = 6
  desired_capacity  = 2
  ami_id            = var.app_ami_id
}

###############################################################################
# RDS Global Database — Primary Writer
###############################################################################
module "rds_primary" {
  source = "../../modules/rds"

  identifier              = "dr-global-cluster"
  engine                  = "aurora-postgresql"
  engine_version          = "15.4"
  instance_class          = "db.r6g.large"
  database_subnets        = module.vpc_primary.database_subnet_ids
  vpc_id                  = module.vpc_primary.vpc_id
  app_sg_id               = module.ec2_primary.security_group_id
  is_primary              = true
  global_cluster_id       = "dr-global-cluster"
  backup_retention_period = 7
  deletion_protection     = true
  storage_encrypted       = true
}

###############################################################################
# CloudWatch Alarms — Primary
###############################################################################
resource "aws_cloudwatch_metric_alarm" "rds_cpu_high" {
  alarm_name          = "primary-rds-cpu-high"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/RDS"
  period              = 60
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "RDS CPU above 80% — potential failover trigger"
  alarm_actions       = [aws_sns_topic.dr_alerts.arn]

  dimensions = {
    DBClusterIdentifier = module.rds_primary.cluster_id
  }
}

resource "aws_cloudwatch_metric_alarm" "alb_5xx_errors" {
  alarm_name          = "primary-alb-5xx-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "HTTPCode_ELB_5XX_Count"
  namespace           = "AWS/ApplicationELB"
  period              = 60
  statistic           = "Sum"
  threshold           = 10
  alarm_description   = "ALB 5xx errors — potential failover trigger"
  alarm_actions       = [aws_sns_topic.dr_alerts.arn]

  dimensions = {
    LoadBalancer = module.alb_primary.arn_suffix
  }
}

###############################################################################
# SNS — DR Alerts
###############################################################################
resource "aws_sns_topic" "dr_alerts" {
  name              = "dr-alerts-primary"
  kms_master_key_id = "alias/aws/sns"
}

resource "aws_sns_topic_subscription" "email_alert" {
  topic_arn = aws_sns_topic.dr_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}
