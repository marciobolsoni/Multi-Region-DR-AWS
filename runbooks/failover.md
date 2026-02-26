# Runbook: Failover and Failback Procedures

This runbook provides step-by-step instructions for managing a disaster recovery event, including both automated and manual failover, as well as the procedure for failing back to the primary region once it has been restored.

## Automated Failover (Primary Procedure)

The system is designed to fail over automatically. This runbook section describes the expected sequence of events and the key monitoring points.

**Trigger:** Route 53 health check for the primary region (`eu-west-1`) fails for 3 consecutive checks (30 seconds).

### Monitoring the Failover

1.  **Receive Alert:** An alert will be sent from the `dr-global-alerts` SNS topic with the subject `ALARM: "route53-primary-health-check-failed"`. This is the primary indicator that an automated failover has begun.

2.  **Check Route 53 Console:**
    - Navigate to the Route 53 Health Checks dashboard.
    - Confirm that the health check for the primary ALB is marked as `Unhealthy`.

3.  **Check DNS Resolution:**
    - Use a tool like `dig` or an online DNS checker to query `app.yourdomain.com`.
    - The IP address should change from the primary ALB to the secondary ALB within 60-90 seconds of the alert.
    ```bash
    dig app.yourdomain.com
    ```

4.  **Check Secondary Region Resources:**
    - In the EC2 console for `eu-central-1`, verify that the Auto Scaling Group is scaling out to its new desired capacity (e.g., 4 instances).
    - In the RDS console for `eu-central-1`, the `dr-global-cluster-secondary` will still be a reader at this point. **Database promotion is a manual step.**

### Manual Step: Promote Secondary Database

This is the most critical manual action required to complete the failover.

1.  **Navigate to RDS Console:** Go to the RDS dashboard in the secondary region (`eu-central-1`).

2.  **Select the Secondary Cluster:** Select the `dr-global-cluster-secondary` database cluster.

3.  **Promote to Standalone:**
    - From the "Actions" menu, choose "Remove from global database".
    - This will detach the cluster from the global topology and promote it to a standalone, writable cluster.
    - This process can take 2-5 minutes.

4.  **Update Application Configuration (If necessary):** The application should be configured to use the cluster endpoint. If it was using a read-only endpoint, you may need to update its configuration to point to the new writer endpoint and restart the application.

5.  **Verify Application Health:** Once the database is promoted and the application instances are healthy, access `https://app.yourdomain.com/health` to confirm the application is fully operational.

## Manual Failover

A manual failover may be required if the automated health checks do not detect an issue (e.g., data corruption, application-level bug). The provided `failover.sh` script automates these steps.

**To run the script:**

```bash
# First, perform a dry run to see what will happen
./scripts/failover.sh --dry-run

# If the plan is correct, execute the failover
./scripts/failover.sh
```

**Manual Steps (if script fails):**

1.  **Promote RDS:** Follow the "Promote Secondary Database" steps above.
2.  **Scale Secondary ASG:** Manually update the desired capacity of the secondary Auto Scaling Group in the `eu-central-1` EC2 console.
3.  **Update Route 53 (if necessary):** If the health checks haven't triggered, you may need to manually update the Route 53 record to point to the secondary ALB. This is generally not recommended; it is better to trigger the health check failure (e.g., by stopping the primary ALB).

## Failback Procedure

Once the primary region (`eu-west-1`) has been fully restored and tested, follow these steps to fail back and return to normal operation.

1.  **Verify Primary Region Health:**
    - Thoroughly test the application and infrastructure in `eu-west-1`.
    - Ensure the ALB health checks are passing and the database is accessible.

2.  **Re-establish the Global Database:**
    - The old primary database in `eu-west-1` is now a standalone cluster. The secondary database in `eu-central-1` is also a standalone (writer) cluster.
    - You must decide which one is the source of truth. Typically, you will need to replicate data from the (former) secondary back to the primary.
    - **Option A (Recommended):** Use AWS Database Migration Service (DMS) to replicate changes that occurred during the outage from the Frankfurt database back to the Ireland database.
    - **Option B (Simpler, with downtime):**
        1.  Take a final snapshot of the Frankfurt database.
        2.  Restore this snapshot into the Ireland region, overwriting the old primary.
        3.  Re-create the Global Database from the restored Ireland cluster.

3.  **Add Secondary as Reader:** Once the Global Database is re-created with Ireland as the writer, add the Frankfurt cluster back as a reader region.

4.  **Switch DNS back to Primary:**
    - Because the Route 53 health check for the primary region is now healthy, Route 53 will **automatically** fail back once it detects a healthy state.
    - Monitor DNS to confirm that traffic shifts back to the primary ALB.

5.  **Scale Down Secondary Region:**
    - Once traffic has fully shifted back to the primary region, update the Auto Scaling Group in `eu-central-1` to scale back down to its warm standby capacity (1 `t3.small` instance).

This process can be partially automated with the `failback.sh` script, but the database re-synchronization step requires careful manual intervention.
