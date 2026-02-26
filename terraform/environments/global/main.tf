###############################################################################
# Multi-Region DR Strategy — GLOBAL RESOURCES (Route 53 + Health Checks)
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
    key            = "global/terraform.tfstate"
    region         = "eu-west-1"
    dynamodb_table = "terraform-lock"
    encrypt        = true
  }
}

provider "aws" {
  region = "us-east-1"   # Route 53 health checks must be created in us-east-1
}

###############################################################################
# Route 53 — Health Check: Primary Region (eu-west-1)
###############################################################################
resource "aws_route53_health_check" "primary" {
  fqdn              = var.primary_alb_dns
  port              = 443
  type              = "HTTPS"
  resource_path     = "/health"
  failure_threshold = 3
  request_interval  = 10   # 10-second intervals for fast detection

  tags = {
    Name    = "dr-primary-health-check"
    Region  = "eu-west-1"
    Project = "multi-region-dr"
  }
}

###############################################################################
# Route 53 — Health Check: Secondary Region (eu-central-1)
###############################################################################
resource "aws_route53_health_check" "secondary" {
  fqdn              = var.secondary_alb_dns
  port              = 443
  type              = "HTTPS"
  resource_path     = "/health"
  failure_threshold = 3
  request_interval  = 10

  tags = {
    Name    = "dr-secondary-health-check"
    Region  = "eu-central-1"
    Project = "multi-region-dr"
  }
}

###############################################################################
# Route 53 — Hosted Zone
###############################################################################
data "aws_route53_zone" "main" {
  name         = var.domain_name
  private_zone = false
}

###############################################################################
# Route 53 — Failover DNS Records
# PRIMARY: Active (routes all traffic here when healthy)
# SECONDARY: Passive (receives traffic only when primary fails)
###############################################################################
resource "aws_route53_record" "primary" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = "app.${var.domain_name}"
  type    = "A"

  failover_routing_policy {
    type = "PRIMARY"
  }

  set_identifier  = "primary"
  health_check_id = aws_route53_health_check.primary.id

  alias {
    name                   = var.primary_alb_dns
    zone_id                = var.primary_alb_zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "secondary" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = "app.${var.domain_name}"
  type    = "A"

  failover_routing_policy {
    type = "SECONDARY"
  }

  set_identifier  = "secondary"
  health_check_id = aws_route53_health_check.secondary.id

  alias {
    name                   = var.secondary_alb_dns
    zone_id                = var.secondary_alb_zone_id
    evaluate_target_health = true
  }
}

###############################################################################
# CloudWatch Alarm — Health Check Failure Notification
###############################################################################
resource "aws_cloudwatch_metric_alarm" "primary_health_check_failed" {
  alarm_name          = "route53-primary-health-check-failed"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "HealthCheckStatus"
  namespace           = "AWS/Route53"
  period              = 60
  statistic           = "Minimum"
  threshold           = 1
  alarm_description   = "Route53 primary health check FAILED — failover initiated to eu-central-1"
  alarm_actions       = [aws_sns_topic.global_alerts.arn]
  ok_actions          = [aws_sns_topic.global_alerts.arn]

  dimensions = {
    HealthCheckId = aws_route53_health_check.primary.id
  }
}

###############################################################################
# SNS — Global DR Alerts
###############################################################################
resource "aws_sns_topic" "global_alerts" {
  name = "dr-global-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.global_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}
