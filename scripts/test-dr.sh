#!/usr/bin/env bash
###############################################################################
# DR TEST SCRIPT — Validates the DR setup without causing actual failover
# Author: Marcio Bolsoni | marciobolsoni.cloud
#
# Usage: ./scripts/test-dr.sh
###############################################################################
set -euo pipefail

PRIMARY_REGION="eu-west-1"
SECONDARY_REGION="eu-central-1"
PASS=0; FAIL=0

log()  { echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] $*"; }
pass() { echo "  ✅ PASS: $*"; ((PASS++)); }
fail() { echo "  ❌ FAIL: $*"; ((FAIL++)); }

log "=== DR Validation Test Suite ==="

# ── Test 1: Route 53 Health Checks ───────────────────────────
log "Test 1 — Route 53 Health Checks"
HC_STATUS=$(aws route53 get-health-check-status \
  --health-check-id "$(aws route53 list-health-checks \
    --query "HealthChecks[?contains(HealthCheckConfig.FullyQualifiedDomainName,'primary')].Id" \
    --output text)" \
  --query "HealthCheckObservations[0].StatusReport.Status" \
  --output text 2>/dev/null || echo "UNKNOWN")

[[ "$HC_STATUS" == *"Success"* ]] \
  && pass "Primary health check is healthy" \
  || fail "Primary health check status: $HC_STATUS"

# ── Test 2: RDS Global Cluster Replication Lag ────────────────
log "Test 2 — RDS Replication Lag"
LAG=$(aws cloudwatch get-metric-statistics \
  --region "$SECONDARY_REGION" \
  --namespace "AWS/RDS" \
  --metric-name "AuroraGlobalDBReplicationLag" \
  --dimensions Name=DBClusterIdentifier,Value=dr-global-cluster-secondary \
  --start-time "$(date -u -d '5 minutes ago' '+%Y-%m-%dT%H:%M:%SZ')" \
  --end-time "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
  --period 300 \
  --statistics Average \
  --query "Datapoints[0].Average" \
  --output text 2>/dev/null || echo "N/A")

if [[ "$LAG" != "N/A" ]] && (( $(echo "$LAG < 1000" | bc -l) )); then
  pass "RDS replication lag: ${LAG}ms (< 1000ms threshold)"
else
  fail "RDS replication lag: $LAG (check replication health)"
fi

# ── Test 3: Secondary ALB Health ─────────────────────────────
log "Test 3 — Secondary ALB Health"
SECONDARY_ALB=$(aws elbv2 describe-load-balancers \
  --region "$SECONDARY_REGION" \
  --query "LoadBalancers[?contains(LoadBalancerName,'dr-secondary')].DNSName" \
  --output text)

curl -sf --max-time 10 "https://$SECONDARY_ALB/health" &>/dev/null \
  && pass "Secondary ALB health check passed" \
  || fail "Secondary ALB health check failed"

# ── Test 4: Secondary ASG Capacity ───────────────────────────
log "Test 4 — Secondary ASG Warm Standby"
DESIRED=$(aws autoscaling describe-auto-scaling-groups \
  --region "$SECONDARY_REGION" \
  --query "AutoScalingGroups[?contains(AutoScalingGroupName,'dr-secondary')].DesiredCapacity" \
  --output text)

[[ "$DESIRED" -ge 1 ]] \
  && pass "Secondary ASG has $DESIRED instance(s) running (warm standby)" \
  || fail "Secondary ASG has 0 instances — warm standby not ready"

# ── Test 5: CloudWatch Alarms ─────────────────────────────────
log "Test 5 — CloudWatch Alarm States"
ALARM_STATE=$(aws cloudwatch describe-alarms \
  --alarm-names "route53-primary-health-check-failed" \
  --query "MetricAlarms[0].StateValue" \
  --output text 2>/dev/null || echo "NOT_FOUND")

[[ "$ALARM_STATE" == "OK" ]] \
  && pass "Route53 failover alarm is in OK state" \
  || fail "Route53 failover alarm state: $ALARM_STATE"

# ── Summary ───────────────────────────────────────────────────
log ""
log "=== DR Test Results ==="
log "PASSED: $PASS | FAILED: $FAIL"
[[ "$FAIL" -eq 0 ]] && log "✅ All DR tests passed. System is ready for failover." \
                     || log "⚠️  $FAIL test(s) failed. Review before relying on DR."
