#!/usr/bin/env bash
###############################################################################
# FAILBACK SCRIPT
# Restores the primary region and re-establishes the Global RDS cluster.
# Author: Marcio Bolsoni | marciobolsoni.cloud
#
# Usage: ./scripts/failback.sh [--dry-run]
###############################################################################
set -euo pipefail

PRIMARY_REGION="eu-west-1"
SECONDARY_REGION="eu-central-1"
GLOBAL_CLUSTER_ID="dr-global-cluster"
PRIMARY_CLUSTER_ID="dr-global-cluster"
SECONDARY_CLUSTER_ID="dr-global-cluster-secondary"
DRY_RUN=false

[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=true

log()  { echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] $*"; }
die()  { echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] ❌ $*" >&2; exit 1; }

log "=== Multi-Region DR — FAILBACK INITIATED ==="

# ── Step 1: Verify primary is healthy again ───────────────────
log "Step 1/4 — Verifying primary region is healthy..."
PRIMARY_ALB=$(aws elbv2 describe-load-balancers \
  --region "$PRIMARY_REGION" \
  --query "LoadBalancers[?contains(LoadBalancerName,'dr-primary')].DNSName" \
  --output text)

curl -sf --max-time 10 "https://$PRIMARY_ALB/health" \
  || die "Primary region is still unhealthy. Cannot failback yet."

log "Primary region is healthy. Proceeding with failback."

# ── Step 2: Re-create RDS Global Cluster ─────────────────────
log "Step 2/4 — Re-creating RDS Global Cluster with primary as writer..."
if [[ "$DRY_RUN" == "false" ]]; then
  aws rds create-global-cluster \
    --region "$PRIMARY_REGION" \
    --global-cluster-identifier "$GLOBAL_CLUSTER_ID" \
    --source-db-cluster-identifier \
      "arn:aws:rds:$PRIMARY_REGION:$(aws sts get-caller-identity --query Account --output text):cluster:$PRIMARY_CLUSTER_ID"

  log "Adding secondary cluster back as reader..."
  aws rds add-region-to-global-cluster \
    --global-cluster-identifier "$GLOBAL_CLUSTER_ID" \
    --target-db-cluster-identifier \
      "arn:aws:rds:$SECONDARY_REGION:$(aws sts get-caller-identity --query Account --output text):cluster:$SECONDARY_CLUSTER_ID"
