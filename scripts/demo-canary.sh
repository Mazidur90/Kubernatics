#!/usr/bin/env bash
# demo-canary.sh
# Interactive demo script for the canary deployment walkthrough.
# Run this to narrate the canary phases step-by-step.

set -euo pipefail

NS="canary-demo"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ISTIO="${ROOT_DIR}/service-mesh/istio"

BLUE='\033[0;34m'; GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; NC='\033[0m'

pause() { echo -e "\n${YELLOW}Press ENTER to continue...${NC}"; read -r; }
step()  { echo -e "\n${BLUE}══ $* ══${NC}"; }
ok()    { echo -e "${GREEN}✓ $*${NC}"; }
warn()  { echo -e "${YELLOW}⚠ $*${NC}"; }

step "DEMO: Zero-Touch GitOps + Canary Deployment"
echo "This demo walks through a progressive canary delivery."
echo "Architecture: Istio VirtualService controls traffic weights."
pause

# ── Check cluster state ───────────────────────────────────────────────────────
step "1. Check current state"
kubectl get pods -n "${NS}"
kubectl get vs -n "${NS}"
pause

# ── Start canary at 5% ────────────────────────────────────────────────────────
step "2. Deploy backend v2 — start at 5% canary"
kubectl apply -f "${ISTIO}/virtual-service-canary.yaml"
echo ""
echo "Traffic split:"
echo "  v1 (stable): 95%"
echo "  v2 (canary):  5%"
echo ""
echo "Watch live (press Ctrl+C to stop):"
echo "  kubectl run -it --rm load-gen --image=busybox --restart=Never -- \\"
echo "    sh -c 'while true; do wget -qO- http://backend/api | grep version; done'"
pause

# ── Show header-based routing ─────────────────────────────────────────────────
step "3. Test canary with header bypass (QA testing)"
echo "Force v2 without changing traffic weights:"
echo '  curl -H "X-Canary: always" http://backend/api'
echo ""
echo "Force v1 (escape hatch):"
echo '  curl -H "X-Canary: never" http://backend/api'
pause

# ── Simulate good canary → promote ───────────────────────────────────────────
step "4. Healthy canary → promote to 50%"
kubectl apply -f "${ISTIO}/virtual-service-canary-50.yaml"
ok "Traffic split → 50/50"
kubectl get vs backend -n "${NS}" -o yaml | grep -A 10 "route:"
pause

# ── Simulate BAD canary → rollback ────────────────────────────────────────────
step "5. Inject errors into canary (simulate regression)"
warn "Setting ERROR_RATE=0.3 on backend-v2 (30% of canary requests will fail)"
kubectl set env deployment/backend-v2 ERROR_RATE=0.3 -n "${NS}"
echo ""
echo "Watch error rate climb in Prometheus:"
echo '  rate(istio_requests_total{destination_workload="backend-v2",response_code=~"5.."}[1m])'
pause

step "6. ROLLBACK — route 100% to v1"
kubectl apply -f "${ISTIO}/virtual-service-rollback.yaml"
ok "Rollback complete. 100% traffic → v1."

# Restore v2 to healthy state
kubectl set env deployment/backend-v2 ERROR_RATE=0.0 -n "${NS}"
ok "Error injection cleared"
pause

# ── Promote to 100% ──────────────────────────────────────────────────────────
step "7. Healthy v2 → promote to 100%"
kubectl apply -f "${ISTIO}/virtual-service-canary.yaml"  # 5% again
echo "Running automated canary controller (would run 30 minutes in prod)..."
echo "For demo: promoting immediately to 100%"
sleep 3
kubectl apply -f "${ISTIO}/virtual-service-full-v2.yaml"
ok "v2 fully promoted."
echo ""
echo "Scale down old v1:"
kubectl scale deployment backend-v1 --replicas=0 -n "${NS}"
ok "v1 scaled to 0. v2 is now stable."
pause

step "Demo complete"
cat <<EOF
Key concepts demonstrated:
  1. Istio VirtualService weights control % traffic per version
  2. DestinationRule subsets map to pod labels (version: v1 / v2)
  3. Header-based routing lets QA test canary without affecting users
  4. Circuit breaker (outlierDetection) ejects unhealthy pods automatically
  5. Rollback = one kubectl apply, zero downtime, ~1 second to take effect
  6. Automated controller monitors error_rate + p99 and rolls back on threshold breach

Grafana: istioctl dashboard grafana
Kiali:   istioctl dashboard kiali
EOF
