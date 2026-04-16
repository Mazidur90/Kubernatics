#!/usr/bin/env bash
# canary-controller.sh
# Automated canary promotion and rollback controller.
#
# Monitors canary error rate and p99 latency via Prometheus.
# Automatically rolls back if thresholds breached.
# Automatically promotes if canary is healthy for OBSERVE_MINUTES.
#
# Usage:
#   ./canary-controller.sh [--dry-run] [--phase 5|50|100]
#
# Requirements: kubectl, curl, jq

set -euo pipefail

# ── Config ────────────────────────────────────────────────────────────────────
NAMESPACE="${NAMESPACE:-canary-demo}"
PROM_URL="${PROM_URL:-http://prometheus.istio-system.svc.cluster.local:9090}"
OBSERVE_MINUTES="${OBSERVE_MINUTES:-30}"    # Minutes to observe before promoting
CHECK_INTERVAL="${CHECK_INTERVAL:-60}"      # Seconds between checks

# Rollback thresholds
ERROR_RATE_THRESHOLD="${ERROR_RATE_THRESHOLD:-0.05}"   # 5% error rate
P99_LATENCY_THRESHOLD="${P99_LATENCY_THRESHOLD:-500}"  # 500ms p99

DRY_RUN="${DRY_RUN:-false}"
INITIAL_PHASE="${1:-5}"

# Colors
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

log()     { echo -e "${NC}[$(date '+%H:%M:%S')] $*${NC}"; }
success() { echo -e "${GREEN}[$(date '+%H:%M:%S')] ✓ $*${NC}"; }
warn()    { echo -e "${YELLOW}[$(date '+%H:%M:%S')] ⚠ $*${NC}"; }
error()   { echo -e "${RED}[$(date '+%H:%M:%S')] ✗ $*${NC}"; }

# ── Prometheus queries ─────────────────────────────────────────────────────────
prom_query() {
  local query="$1"
  curl -sf "${PROM_URL}/api/v1/query" \
    --data-urlencode "query=${query}" \
    | jq -r '.data.result[0].value[1] // "0"'
}

get_error_rate() {
  # 5xx errors from canary v2 over last 5 minutes
  prom_query 'sum(rate(istio_requests_total{destination_workload="backend-v2",response_code=~"5.."}[5m])) / sum(rate(istio_requests_total{destination_workload="backend-v2"}[5m]))'
}

get_p99_latency() {
  # p99 latency in milliseconds for canary v2 over last 5 minutes
  prom_query 'histogram_quantile(0.99, sum(rate(istio_request_duration_milliseconds_bucket{destination_workload="backend-v2"}[5m])) by (le))'
}

get_canary_rps() {
  prom_query 'sum(rate(istio_requests_total{destination_workload="backend-v2"}[5m]))'
}

# ── Traffic management ─────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ISTIO_DIR="${SCRIPT_DIR}/../istio"

apply_vs() {
  local file="$1"
  local desc="$2"
  log "Applying VirtualService: ${desc}"
  if [[ "${DRY_RUN}" == "true" ]]; then
    warn "[DRY RUN] Would apply: ${file}"
  else
    kubectl apply -f "${file}" -n "${NAMESPACE}"
  fi
}

rollback() {
  error "ROLLBACK TRIGGERED — routing 100% traffic to v1"
  # Stamp timestamp in the rollback VS
  sed "s/TIMESTAMP/$(date -u +%Y-%m-%dT%H:%M:%SZ)/" \
    "${ISTIO_DIR}/virtual-service-rollback.yaml" \
    | kubectl apply -f - -n "${NAMESPACE}"
  success "Rollback complete. All traffic → v1."
  exit 1
}

promote_to_50() {
  success "Promoting canary to 50%"
  apply_vs "${ISTIO_DIR}/virtual-service-canary-50.yaml" "50% canary"
}

promote_to_100() {
  success "Canary validated! Promoting to 100% v2"
  apply_vs "${ISTIO_DIR}/virtual-service-full-v2.yaml" "100% v2"
  log "Scale down v1 deployment..."
  if [[ "${DRY_RUN}" != "true" ]]; then
    kubectl scale deployment backend-v1 --replicas=0 -n "${NAMESPACE}"
  fi
  success "Canary promotion complete. v2 is now stable."
  exit 0
}

# ── Main loop ─────────────────────────────────────────────────────────────────
main() {
  local phase="${INITIAL_PHASE}"
  local healthy_checks=0
  local required_healthy=$(( OBSERVE_MINUTES * 60 / CHECK_INTERVAL ))

  log "Canary controller started"
  log "  Namespace:        ${NAMESPACE}"
  log "  Prometheus:       ${PROM_URL}"
  log "  Error threshold:  ${ERROR_RATE_THRESHOLD} ($(echo "${ERROR_RATE_THRESHOLD} * 100" | bc)%)"
  log "  p99 threshold:    ${P99_LATENCY_THRESHOLD}ms"
  log "  Observe time:     ${OBSERVE_MINUTES}m (${required_healthy} healthy checks needed)"
  log "  Check interval:   ${CHECK_INTERVAL}s"
  log "  Initial phase:    ${phase}%"
  echo ""

  # Apply initial canary VirtualService
  apply_vs "${ISTIO_DIR}/virtual-service-canary.yaml" "5% canary"

  while true; do
    sleep "${CHECK_INTERVAL}"

    error_rate=$(get_error_rate)
    p99_latency=$(get_p99_latency)
    rps=$(get_canary_rps)

    log "Phase ${phase}% | rps=${rps} | error_rate=${error_rate} | p99=${p99_latency}ms | healthy_streak=${healthy_checks}/${required_healthy}"

    # ── Check rollback thresholds ──────────────────────────────────────────
    if (( $(echo "${error_rate} > ${ERROR_RATE_THRESHOLD}" | bc -l) )); then
      error "Error rate ${error_rate} exceeds threshold ${ERROR_RATE_THRESHOLD}"
      rollback
    fi

    if (( $(echo "${p99_latency} > ${P99_LATENCY_THRESHOLD}" | bc -l) )); then
      error "p99 latency ${p99_latency}ms exceeds threshold ${P99_LATENCY_THRESHOLD}ms"
      rollback
    fi

    # ── Healthy check ──────────────────────────────────────────────────────
    healthy_checks=$(( healthy_checks + 1 ))

    # ── Phase promotions ───────────────────────────────────────────────────
    if [[ "${phase}" == "5" ]] && (( healthy_checks >= required_healthy / 2 )); then
      warn "5% phase healthy — promoting to 50%"
      promote_to_50
      phase="50"
      healthy_checks=0

    elif [[ "${phase}" == "50" ]] && (( healthy_checks >= required_healthy / 2 )); then
      promote_to_100
    fi
  done
}

# Parse flags
for arg in "$@"; do
  case $arg in
    --dry-run) DRY_RUN=true ;;
    --phase)   shift; INITIAL_PHASE="$1" ;;
  esac
done

main
