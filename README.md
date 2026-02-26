# Multi-Region DR Strategy for AWS

![Architecture Overview](diagrams/architecture-overview.png)

This project provides a complete, production-ready infrastructure-as-code solution for a multi-region disaster recovery (DR) strategy on AWS. It is designed to ensure high availability and business continuity for a critical web application by implementing automated failover between two AWS regions: `eu-west-1` (Ireland) as the primary and `eu-central-1` (Frankfurt) as the secondary.

The core of this strategy is to achieve a **Recovery Time Objective (RTO) of under 5 minutes** and a **Recovery Point Objective (RPO) of approximately 1 second**.

**Author:** Marcio Bolsoni
**Portfolio:** [marciobolsoni.cloud](https://marciobolsoni.cloud)

---

## Table of Contents

- [Key Features](#key-features)
- [Architecture](#architecture)
  - [Primary Region (Active)](#primary-region-active)
  - [Secondary Region (Warm Standby)](#secondary-region-warm-standby)
  - [Global Services](#global-services)
- [Failover Mechanism](#failover-mechanism)
- [Technology Stack](#technology-stack)
- [Repository Structure](#repository-structure)
- [Deployment](#deployment)
- [DR Testing](#dr-testing)
- [Runbooks](#runbooks)

---

## Key Features

| Feature | Description |
|---|---|
| **Automated Failover** | Route 53 health checks automatically detect primary region failure and reroute all user traffic to the secondary region. |
| **Low RTO (< 5 min)** | A combination of fast health check intervals (10s), low DNS TTLs (60s), and a warm standby architecture ensures the application is back online in under 5 minutes. |
| **Low RPO (≈ 1 sec)** | Amazon Aurora Global Database provides continuous, asynchronous replication with a typical lag of under one second, minimizing data loss during a failover event. |
| **Infrastructure as Code** | The entire infrastructure is defined and managed using Terraform, enabling consistent, repeatable, and version-controlled deployments. |
| **CI/CD Automation** | A GitHub Actions workflow automates the testing, validation, and deployment of infrastructure changes. |
| **Cost-Optimized Standby** | The secondary region runs on minimal capacity (one `t3.small` EC2 instance) during normal operation and automatically scales up to full production capacity upon failover. |

## Architecture

The architecture is split across two AWS regions and utilizes global services for routing and health monitoring.

### Primary Region (Active)

Located in `eu-west-1` (Ireland), this region handles all user traffic during normal operation. It is a fully-provisioned, highly available environment:

- **VPC:** Multi-AZ VPC with public, private, and database subnets.
- **Application Load Balancer (ALB):** Distributes traffic across multiple EC2 instances.
- **Auto Scaling Group:** Manages a fleet of `t3.medium` EC2 instances running the application, scaling based on CPU load.
- **Aurora Global Database (Writer):** The primary writer instance of the PostgreSQL-compatible global database.

### Secondary Region (Warm Standby)

Located in `eu-central-1` (Frankfurt), this region is a scaled-down, cost-optimized replica of the primary environment. It does not serve traffic unless a failover occurs.

- **VPC:** Similar network structure to the primary region.
- **Application Load Balancer (ALB):** Ready to accept traffic upon failover.
- **Auto Scaling Group:** Runs a single `t3.small` instance to keep the environment warm and ready. It is configured to automatically scale out to full capacity when a failover is triggered by a CloudWatch alarm.
- **Aurora Global Database (Reader):** A read-replica of the global database, continuously updated from the primary writer with sub-second latency.

### Global Services

- **Route 53:** Manages the application's public DNS (`app.yourdomain.com`) with a failover routing policy.
- **Route 53 Health Checks:** Monitor the health of the primary ALB endpoint every 10 seconds from multiple global locations. If 3 consecutive checks fail, Route 53 deems the primary region unhealthy.

## Failover Mechanism

The automated failover process is a sequence of events designed to restore service as quickly as possible.

![Failover Workflow](diagrams/failover-workflow.png)

1.  **Detection (0-30s):** Route 53 health checks fail to get a `200 OK` response from the primary ALB's `/health` endpoint for 3 consecutive attempts.
2.  **DNS Failover (30-90s):** Route 53 automatically updates the DNS `A` record for `app.yourdomain.com` to point to the secondary region's ALB. DNS propagation completes within ~60 seconds due to the low TTL.
3.  **Secondary Activation (30s - 3min):**
    - A CloudWatch alarm, triggered by the failed health check metric, invokes a scaling policy on the secondary region's Auto Scaling Group.
    - The ASG scales from 1 `t3.small` instance to 4 `t3.medium` instances.
    - The application, running on a pre-baked AMI, starts and becomes healthy.
4.  **Database Promotion (2-4min):**
    - The Aurora Global Database in the secondary region is manually or automatically promoted to be the new primary writer cluster. This process detaches it from the old global cluster.
5.  **Service Restored (< 5min):** The application in the secondary region is now fully operational, connected to its own writer database, and serving all user traffic.

![RTO Timeline](diagrams/rto-timeline.png)

## Technology Stack

- **Cloud:** AWS
- **Infrastructure as Code:** Terraform
- **CI/CD:** GitHub Actions
- **Database:** Amazon Aurora Global Database (PostgreSQL)
- **Compute:** EC2, Auto Scaling
- **Networking:** VPC, Route 53, Application Load Balancer
- **Monitoring:** CloudWatch, SNS
- **Diagrams:** Mermaid.js

## Repository Structure

```
.github/
└── workflows/          # GitHub Actions CI/CD pipeline
diagrams/
└── *.png, *.mmd        # Architecture diagrams (source and rendered)
docs/
└── architecture.md     # Detailed architecture deep-dive
runbooks/
└── failover.md         # Manual failover and failback procedures
scripts/
├── failover.sh         # Manual failover script
├── failback.sh         # Manual failback script
└── test-dr.sh          # Script to validate DR readiness
terraform/
├── environments/       # Terraform environments (primary, secondary, global)
│   ├── primary/
│   ├── secondary/
│   └── global/
└── modules/            # Reusable Terraform modules (VPC, RDS, ALB, EC2)
    ├── vpc/
    ├── rds/
    ├── alb/
    └── ec2/
README.md               # This file
```

## Deployment

This project is deployed via the GitHub Actions workflow defined in `.github/workflows/terraform.yml`. The pipeline is triggered on a push or pull request to the `main` branch.

**Workflow Steps:**

1.  **Validate & Plan:** On every PR, the workflow runs `terraform init`, `validate`, and `plan` for all three environments (primary, secondary, global).
2.  **Security Scan:** `tfsec` is run to scan the Terraform code for security vulnerabilities.
3.  **Apply:** On a merge to `main`, the workflow applies the changes in a specific order:
    1.  `apply-primary`
    2.  `apply-secondary`
    3.  `apply-global`

**Manual Deployment:**

To deploy manually, navigate to each environment directory (`terraform/environments/*`) and run:

```bash
# 1. Initialize Terraform
terraform init

# 2. Review the plan
terraform plan

# 3. Apply the changes
terraform apply
```

## DR Testing

A validation script is provided to test the readiness of the DR environment without initiating a real failover.

```bash
./scripts/test-dr.sh
```

This script checks:
- Route 53 health check status.
- RDS replication lag.
- Secondary ALB health.
- Secondary ASG capacity.
- CloudWatch alarm states.

## Runbooks

Detailed operational procedures are located in the `runbooks/` directory:

- **[Failover Runbook](runbooks/failover.md):** Step-by-step guide for both automated and manual failover and failback procedures.
