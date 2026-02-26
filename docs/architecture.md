# Architecture Deep-Dive

This document provides a detailed breakdown of the components and design decisions behind the Multi-Region DR Strategy project.

## Network Topology

![Network Topology](diagrams/network-topology.png)

### VPC Design

Both the primary (`eu-west-1`) and secondary (`eu-central-1`) regions use a similar VPC structure, built for high availability and security.

- **CIDR Blocks:** Non-overlapping CIDR blocks are used to prevent any future issues with VPC peering or other network integrations (`10.0.0.0/16` for primary, `10.1.0.0/16` for secondary).
- **Subnet Tiers:** The VPC is segmented into three tiers:
  - **Public Subnets:** Host internet-facing resources, primarily the Application Load Balancer (ALB) nodes and NAT Gateways. These subnets have a route to an Internet Gateway.
  - **Private Subnets:** Host the application EC2 instances. These instances are not directly accessible from the internet and route outbound traffic through NAT Gateways in the public subnets.
  - **Database Subnets:** Host the RDS Aurora cluster instances. These subnets are the most secure, with no route to the internet. They only allow traffic from the application security group on the PostgreSQL port (5432).
- **Multi-AZ Deployment:** All subnet tiers are spread across three Availability Zones (AZs) in the primary region to provide high availability within the region itself. The secondary region uses a single AZ for its warm standby resources to optimize costs, but is designed to scale across multiple AZs upon failover.

### Security Groups

A layered security group approach is used to enforce the principle of least privilege:

- **ALB Security Group:** Allows inbound traffic from anywhere (`0.0.0.0/0`) on ports 80 (for HTTP to HTTPS redirection) and 443 (for HTTPS).
- **Application Security Group:** Allows inbound traffic only from the ALB Security Group on the application port (8080). This ensures that all traffic to the application must pass through the load balancer.
- **RDS Security Group:** Allows inbound traffic only from the Application Security Group on the PostgreSQL port (5432). This prevents any direct access to the database from outside the application tier.

## Compute Layer

### Application Load Balancer (ALB)

The ALB serves as the single entry point for all user traffic. It is configured for high performance and security:

- **HTTPS Termination:** The ALB terminates HTTPS traffic using an ACM certificate, offloading SSL/TLS processing from the application instances.
- **HTTP to HTTPS Redirect:** A listener on port 80 automatically redirects all insecure HTTP requests to HTTPS.
- **Health Checks:** The ALB continuously monitors the health of the application instances by polling the `/health` endpoint. Unhealthy instances are automatically removed from the target group.

### Auto Scaling Group (ASG)

The ASG ensures the application has the right amount of compute capacity to meet demand.

- **Primary Region:** Maintains a minimum of 2 `t3.medium` instances and scales up to 6 based on average CPU utilization (targeting 60%).
- **Secondary Region (Warm Standby):** Maintains a single, cost-effective `t3.small` instance. This instance keeps the environment ready for a fast takeover. A CloudWatch alarm tied to the Route 53 health check status triggers a scaling policy to immediately increase the desired capacity to 4 `t3.medium` instances upon failover.
- **Launch Templates:** A version-controlled launch template defines the configuration of the EC2 instances, including the AMI, instance type, IAM role, and user data for bootstrapping.
- **Instance Refresh:** The ASG is configured to perform rolling updates to gracefully replace instances when the launch template is updated, ensuring zero-downtime deployments.

## Database Layer

### Amazon Aurora Global Database

This is the cornerstone of the low-RPO DR strategy.

- **Global Cluster:** A single logical database spans multiple AWS regions.
- **Primary Writer (eu-west-1):** The cluster in the primary region contains the writer instance and one reader instance for high availability. All application writes go to this cluster.
- **Secondary Reader (eu-central-1):** The cluster in the secondary region contains a single reader instance. It is a read-only copy of the primary database.
- **Fast Replication:** Aurora uses a dedicated infrastructure for replication, resulting in a typical lag of less than one second between the primary and secondary regions. This is how the RPO of ~1 second is achieved.
- **Storage-Based Failover:** During a failover, the secondary cluster is promoted to a standalone cluster with full read/write capabilities. This process is much faster than traditional database failover methods.

## Failover Automation

### Route 53 Failover Routing

Route 53 is configured with a **Failover routing policy** for the `app.yourdomain.com` record.

- **Primary Record:** Points to the primary region ALB. It is associated with a health check that monitors the primary ALB.
- **Secondary Record:** Points to the secondary region ALB. This record is passive and only becomes active if the health check for the primary record fails.
- **Health Checks:** These are the triggers for the entire automated failover process. They are configured with aggressive timing (10-second interval, 3-failure threshold) to enable rapid detection of an outage.

### CloudWatch Alarms

CloudWatch provides the monitoring and alerting backbone:

- **Route 53 Health Check Alarm:** An alarm in `us-east-1` monitors the status of the primary health check. When it enters the `ALARM` state (meaning the primary is down), it sends a notification to an SNS topic.
- **Secondary Scale-Out Alarm:** An alarm in the secondary region (`eu-central-1`) also monitors the primary health check status. When the primary fails, this alarm triggers the ASG scaling policy to ramp up capacity in the secondary region.
- **Operational Alarms:** Standard alarms for CPU utilization, 5XX errors, and database connection counts are configured in both regions to alert the operations team to potential issues before they cause a full outage.
