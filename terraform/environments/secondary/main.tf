###############################################################################
# Multi-Region DR Strategy — SECONDARY REGION (eu-central-1 / Frankfurt)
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
    bucket         = "marcio-dr-tfstate-secondary"
    key            = "secondary/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "terraform-lock"
    encrypt        = true
  }
}

provider "aws" {
  region = var.secondary_region
  default_tags {
    tags = {
      Project     = "multi-region-dr"
      Environment = "production-dr"
      ManagedBy   = "terraform"
      Owner       = "marcio-bolsoni"
    }
  }
}

###############################################################################
# VPC — Secondary (Warm Standby)
###############################################################################
module "vpc_secondary" {
  source = "../../modules/vpc"

  name               = "dr-secondary"
  cidr               = "10.1.0.0/16"
  azs                = ["eu-central-1a", "eu-central-1b", "eu-central-1c"]
  public_subnets     = ["10.1.1.0/24", "10.1.2.0/24", "10.1.3.0/24"]
  private_subnets    = ["10.1.11.0/24", "10.1.12.0/24", "10.1.13.0/24"]
  database_subnets   = ["10.1.21.0/24", "10.1.22.0/24", "10.1.23.0/24"]
  enable_nat_gateway = true
  single_nat_gateway = true  # Cost-optimised for standby
}

###############################################################################
# ALB — Secondary (Warm Standby)
###############################################################################
module "alb_secondary" {
  source = "../../modules/alb"

  name              = "dr-secondary-alb"
  vpc_id            = module.vpc_secondary.vpc_id
  public_subnets    = module.vpc_secondary.public_subnet_ids
  certificate_arn   = var.acm_certificate_arn_secondary
  health_check_path = "/health"
}

###############################################################################
# EC2 / Auto Scaling — Secondary (Warm Standby — minimal capacity)
###############################################################################
module "ec2_secondary" {
  source = "../../modules/ec2"

  name             = "dr-secondary-app"
  vpc_id           = module.vpc_secondary.vpc_id
  private_subnets  = module.vpc_secondary.private_subnet_ids
  alb_sg_id        = module.alb_secondary.security_group_id
  target_group_arn = module.alb_secondary.target_group_arn
  instance_type    = "t3.small"   # Scales up on failover
  min_size         = 1
  max_size         = 6
  desired_capacity = 1
  ami_id           = var.app_ami_id
}

###############################################################################
# RDS Global Database — Secondary Reader (promotes on failover)
###############################################################################
module "rds_secondary" {
  source = "../../modules/rds"

  identifier        = "dr-global-cluster-secondary"
  engine            = "aurora-postgresql"
  engine_version    = "15.4"
  instance_class    = "db.r6g.large"
  database_subnets  = module.vpc_secondary.database_subnet_ids
  vpc_id            = module.vpc_secondary.vpc_id
  app_sg_id         = module.ec2_secondary.security_group_id
  is_primary        = false
  global_cluster_id = var.global_cluster_id   # Passed from primary outputs
  storage_encrypted = true
}

###############################################################################
# Auto Scaling Policy — Scale out on failover event
###############################################################################
resource "aws_autoscaling_policy" "scale_out_on_failover" {
  name                   = "dr-secondary-scale-out"
  autoscaling_group_name = module.ec2_secondary.asg_name
  adjustment_type        = "ExactCapacity"
  policy_type            = "SimpleScaling"
  scaling_adjustment     = 4   # Match primary capacity on failover
}

###############################################################################
# CloudWatch Alarm — Trigger scale-out when Route53 health check fails primary
###############################################################################
resource "aws_cloudwatch_metric_alarm" "failover_scale_trigger" {
  alarm_name          = "secondary-failover-scale-trigger"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "HealthCheckStatus"
  namespace           = "AWS/Route53"
  period              = 60
  statistic           = "Minimum"
  threshold           = 1
  alarm_description   = "Primary region health check failed — scale out secondary"
  alarm_actions       = [aws_autoscaling_policy.scale_out_on_failover.arn]

  dimensions = {
    HealthCheckId = var.route53_health_check_id
  }
}
