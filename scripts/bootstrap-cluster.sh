#!/usr/bin/env bash
# bootstrap-cluster.sh
# One-shot script to stand up a local Kind cluster with:
#   - ArgoCD (GitOps controller)
#   - Nginx Ingress
#   - Istio (service mesh)
#   - Prometheus + Grafana (monitoring)
#   - Both demo apps wired up
#
# Prerequisites: docker, kind, kubectl, helm, istioctl
# Tested on: macOS 14, Ubuntu 22.04, WSL2

set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-kubernatics}"
ARGOCD_VERSION="${ARGOCD_VERSION:-v2.10.3}"
ISTIO_VERSION="${ISTIO_VERSION:-1.21.0}"
KUBE_PROM_VERSION="${KUBE_PROM_VERSION:-58.0.0}"

RED='\033[0;31m'; GREEN='\033[0;32m'; BLUE='\033[0;34m'; YELLOW='\033[1;33m'; NC='\033[0m'

step()    { echo -e "\n${BLUE}══ $* ${NC}"; }
success() { echo -e "${GREEN}✓ $*${NC}"; }
warn()    { echo -e "${YELLOW}⚠ $*${NC}"; }
die()     { echo -e "${RED}✗ $*${NC}"; exit 1; }

check_deps() {
  step "Checking dependencies"
  local missing=()
  for cmd in docker kind kubectl helm istioctl; do
    command -v "${cmd}" &>/dev/null && success "${cmd}" || missing+=("${cmd}")
  done
  (( ${#missing[@]} == 0 )) || die "Missing: ${missing[*]}. Install them first."
}

# ── 1. Kind cluster ────────────────────────────────────────────────────────────
create_cluster() {
  step "Creating Kind cluster: ${CLUSTER_NAME}"

  if kind get clusters | grep -q "^${CLUSTER_NAME}$"; then
    warn "Cluster '${CLUSTER_NAME}' already exists. Skipping creation."
    return
  fi

  cat <<EOF | kind create cluster --name "${CLUSTER_NAME}" --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    kubeadmConfigPatches:
      - |
        kind: InitConfiguration
        nodeRegistration:
          kubeletExtraArgs:
            node-labels: "ingress-ready=true"
    extraPortMappings:
      - containerPort: 80
        hostPort: 80
        protocol: TCP
      - containerPort: 443
        hostPort: 443
        protocol: TCP
      - containerPort: 30080    # ArgoCD NodePort
        hostPort: 8088
        protocol: TCP
  - role: worker
  - role: worker
EOF

  kubectl cluster-info --context "kind-${CLUSTER_NAME}"
  success "Cluster created: ${CLUSTER_NAME}"
}

# ── 2. Nginx Ingress ───────────────────────────────────────────────────────────
install_ingress() {
  step "Installing Nginx Ingress"
  kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml
  kubectl wait --namespace ingress-nginx \
    --for=condition=ready pod \
    --selector=app.kubernetes.io/component=controller \
    --timeout=120s
  success "Nginx Ingress ready"
}

# ── 3. ArgoCD ─────────────────────────────────────────────────────────────────
install_argocd() {
  step "Installing ArgoCD ${ARGOCD_VERSION}"

  kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
  kubectl apply -n argocd \
    -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

  echo "Waiting for ArgoCD pods..."
  kubectl wait --namespace argocd \
    --for=condition=ready pod \
    --selector=app.kubernetes.io/name=argocd-server \
    --timeout=180s

  # Expose ArgoCD via NodePort for local access
  kubectl patch svc argocd-server -n argocd \
    -p '{"spec":{"type":"NodePort","ports":[{"port":443,"nodePort":30080}]}}'

  # Get initial admin password
  local password
  password=$(kubectl -n argocd get secret argocd-initial-admin-secret \
    -o jsonpath="{.data.password}" | base64 -d)

  success "ArgoCD installed"
  echo ""
  echo "  URL:      https://localhost:8088"
  echo "  User:     admin"
  echo "  Password: ${password}"
  echo ""
  echo "  argocd login localhost:8088 --insecure --username admin --password ${password}"
}

# ── 4. ArgoCD Applications ──────────────────────────────────────────────────────
deploy_argocd_apps() {
  step "Deploying ArgoCD Applications"
  local script_dir
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  local root_dir="${script_dir}/.."

  kubectl apply -f "${root_dir}/gitops-pipeline/argocd/project.yaml"
  kubectl apply -f "${root_dir}/gitops-pipeline/argocd/application-dev.yaml"

  warn "Edit OWNER placeholder in ArgoCD app manifests to your GitHub username first!"
  warn "Then run: argocd app sync zero-touch-k8s-dev"
  success "ArgoCD Applications applied"
}

# ── 5. Istio ──────────────────────────────────────────────────────────────────
install_istio() {
  step "Installing Istio ${ISTIO_VERSION}"

  # Use the minimal profile — adds Prometheus integration
  istioctl install --set profile=demo -y

  # Enable sidecar injection in canary-demo namespace
  kubectl create namespace canary-demo --dry-run=client -o yaml | kubectl apply -f -
  kubectl label namespace canary-demo istio-injection=enabled --overwrite

  # Install Istio addons (Prometheus, Grafana, Kiali, Jaeger)
  local addons_url="https://raw.githubusercontent.com/istio/istio/release-${ISTIO_VERSION%.*}/samples/addons"
  kubectl apply -f "${addons_url}/prometheus.yaml"
  kubectl apply -f "${addons_url}/grafana.yaml"
  kubectl apply -f "${addons_url}/kiali.yaml"
  kubectl apply -f "${addons_url}/jaeger.yaml"

  echo "Waiting for Istio addons..."
  kubectl wait --namespace istio-system \
    --for=condition=ready pod \
    --selector=app=prometheus \
    --timeout=120s

  success "Istio ${ISTIO_VERSION} installed with addons"
}

# ── 6. Service mesh demo app ──────────────────────────────────────────────────
deploy_service_mesh() {
  step "Deploying service mesh canary demo"
  local script_dir
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  local root_dir="${script_dir}/.."

  kubectl apply -f "${root_dir}/service-mesh/k8s/namespace.yaml"
  kubectl apply -f "${root_dir}/service-mesh/k8s/deployments.yaml"
  kubectl apply -f "${root_dir}/service-mesh/k8s/services.yaml"
  kubectl apply -f "${root_dir}/service-mesh/istio/gateway.yaml"
  kubectl apply -f "${root_dir}/service-mesh/istio/destination-rule.yaml"
  kubectl apply -f "${root_dir}/service-mesh/istio/virtual-service-canary.yaml"
  kubectl apply -f "${root_dir}/service-mesh/monitoring/prometheus-rules.yaml"

  echo "Waiting for deployments..."
  kubectl rollout status deployment/frontend  -n canary-demo --timeout=120s
  kubectl rollout status deployment/backend-v1 -n canary-demo --timeout=120s
  kubectl rollout status deployment/backend-v2 -n canary-demo --timeout=120s

  success "Service mesh demo deployed"
}

# ── 7. Print access info ──────────────────────────────────────────────────────
print_summary() {
  step "Cluster ready"
  cat <<EOF

${GREEN}════════════════════════════════════════════════════════${NC}
${GREEN}  Kubernatics Demo Cluster — Access Guide${NC}
${GREEN}════════════════════════════════════════════════════════${NC}

ArgoCD UI:
  URL:  https://localhost:8088
  User: admin
  Pass: \$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d)

Istio dashboards (run in separate terminal):
  istioctl dashboard grafana    # Traffic dashboards
  istioctl dashboard kiali      # Service topology
  istioctl dashboard jaeger     # Distributed tracing
  istioctl dashboard prometheus # Raw metrics

Canary demo:
  # Trigger canary deployment
  kubectl apply -f service-mesh/istio/virtual-service-canary.yaml

  # Simulate bad canary (30% errors) → watch rollback trigger
  kubectl set env deployment/backend-v2 ERROR_RATE=0.3 -n canary-demo

  # Run automated canary controller
  cd service-mesh && ./scripts/canary-controller.sh

  # Manual rollback
  kubectl apply -f service-mesh/istio/virtual-service-rollback.yaml

${GREEN}════════════════════════════════════════════════════════${NC}
EOF
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
  check_deps
  create_cluster
  install_ingress
  install_argocd
  install_istio
  deploy_service_mesh
  deploy_argocd_apps
  print_summary
}

main "$@"
