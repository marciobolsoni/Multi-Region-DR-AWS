#!/usr/bin/env bash
###############################################################################
# MANUAL FAILOVER SCRIPT
# Promotes the secondary RDS cluster to primary and verifies Route 53 routing.
# Author: Marcio Bolsoni | marciobolsoni.cloud
#
# Usage: ./scripts/failover.sh [--dry-run]
###############################################################################
set -euo pipefail

PRIMARY_REGION="eu-west-1"
SECONDARY_REGION="eu-central-1"
GLOBAL_CLUSTER_ID="dr-global-cluster"
SECONDARY_CLUSTER_ID="dr-global-cluster-secondary"
DOMAIN="app.yourdomain.com"
DRY_RUN=false

[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=true

log()  { echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] $*"; }
warn() { echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] ⚠️  $*" >&2; }
die()  { echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] ❌ $*" >&2; exit 1; }

log "=== Multi-Region DR — FAILOVER INITIATED ==="
log "Primary   : $PRIMARY_REGION"
log "Secondary : $SECONDARY_REGION"
log "Dry run   : $DRY_RUN"

# ── Step 1: Verify primary is actually unhealthy ──────────────
log "Step 1/5 — Checking primary region health..."
PRIMARY_ALB=$(aws elbv2 describe-load-balancers \
  --region "$PRIMARY_REGION" \
  --query "LoadBalancers[?contains(LoadBalancerName,'dr-primary')].DNSName" \
  --output text 2>/dev/null || echo "UNREACHABLE")

if curl -sf --max-time 5 "https://$PRIMARY_ALB/health" &>/dev/null; then
  warn "Primary region appears healthy. Are you sure you want to failover?"
  read -rp "Continue? (yes/no): " CONFIRM
  [[ "$CONFIRM" != "yes" ]] && { log "Failover aborted."; exit 0; }
else
  log "Primary region confirmed unhealthy. Proceeding with failover."
fi

# ── Step 2: Promote secondary RDS cluster ────────────────────
log "Step 2/5 — Promoting secondary RDS cluster to standalone..."
if [[ "$DRY_RUN" == "false" ]]; then
  aws rds remove-from-global-cluster \
    --region "$SECONDARY_REGION" \
    --global-cluster-identifier "$GLOBAL_CLUSTER_ID" \
    --db-cluster-identifier "$SECONDARY_CLUSTER_ID"

  log "Waiting for secondary cluster to become available..."
  aws rds wait db-cluster-available \
    --region "$SECONDARY_REGION" \
    --db-cluster-identifier "$SECONDARY_CLUSTER_ID"
  log "Secondary RDS cluster promoted successfully."
else
  log "[DRY-RUN] Would promote $SECONDARY_CLUSTER_ID in $SECONDARY_REGION"
fi

# ── Step 3: Scale up secondary EC2 ASG ───────────────────────
log "Step 3/5 — Scaling up secondary Auto Scaling Group..."
SECONDARY_ASG=$(aws autoscaling describe-auto-scaling-groups \
  --region "$SECONDARY_REGION" \
  --query "AutoScalingGroups[?contains(AutoScalingGroupName,'dr-secondary')].AutoScalingGroupName" \
  --output text)

if [[ "$DRY_RUN" == "false" ]]; then
  aws autoscaling update-auto-scaling-group \
    --region "$SECONDARY_REGION" \
    --auto-scaling-group-name "$SECONDARY_ASG" \
    --desired-capacity 4 \
    --min-size 2

  log "Waiting for instances to become healthy..."
  sleep 60
else
  log "[DRY-RUN] Would scale $SECONDARY_ASG to desired=4 in $SECONDARY_REGION"
fi

# ── Step 4: Verify Route 53 has switched ─────────────────────
log "Step 4/5 — Verifying Route 53 DNS resolution..."
sleep 30
RESOLVED_IP=$(dig +short "$DOMAIN" | head -1)
log "DNS resolved to: $RESOLVED_IP"

SECONDARY_ALB_IP=$(dig +short "$(aws elbv2 describe-load-balancers \
  --region "$SECONDARY_REGION" \
  --query "LoadBalancers[?contains(LoadBalancerName,'dr-secondary')].DNSName" \
  --output text)" | head -1)

if [[ "$RESOLVED_IP" == "$SECONDARY_ALB_IP" ]]; then
  log "✅ Route 53 has successfully routed traffic to secondary region."
else
  warn "DNS may not have propagated yet. Check again in 60 seconds."
fi

# ── Step 5: Verify application health in secondary ───────────
log "Step 5/5 — Verifying application health in secondary region..."
SECONDARY_ALB_DNS=$(aws elbv2 describe-load-balancers \
  --region "$SECONDARY_REGION" \
  --query "LoadBalancers[?contains(LoadBalancerName,'dr-secondary')].DNSName" \
  --output text)

if curl -sf --max-time 10 "https://$SECONDARY_ALB_DNS/health"; then
  log "✅ Application is healthy in secondary region."
else
  die "Application health check failed in secondary region!"
fi

log ""
log "=== FAILOVER COMPLETE ==="
log "RTO achieved. Secondary region is now serving traffic."
log "Next steps:"
log "  1. Investigate and remediate primary region ($PRIMARY_REGION)"
log "  2. Run ./scripts/failback.sh once primary is restored"
log "  3. Update on-call runbook with incident details"
