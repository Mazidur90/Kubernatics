# Kubernatics: Kubernetes GitOps and Service Mesh Demo

A comprehensive demonstration of modern cloud-native application deployment practices using GitOps, service mesh, canary deployments, and observability.

## Architecture Overview

This project showcases a microservices architecture with:

- **GitOps Pipeline**: ArgoCD for continuous deployment from Git
- **Service Mesh**: Istio for traffic management and observability
- **Canary Deployments**: Automated blue-green with traffic splitting
- **Observability Stack**: Prometheus, Grafana, Jaeger, ELK
- **Security**: Sealed Secrets, network policies, RBAC
- **CI/CD**: GitHub Actions with security scanning

### Components

- **Frontend**: Go web application serving the UI
- **Backend v1/v2**: Go API services with canary deployment
- **Monitoring**: Prometheus rules, Alertmanager, Grafana dashboards
- **Logging**: Elasticsearch, Kibana, Fluentd
- **Tracing**: Jaeger with Istio integration

## Prerequisites

- Kubernetes cluster (v1.24+)
- kubectl configured
- Helm 3
- ArgoCD CLI (optional)
- kubeseal CLI (for Sealed Secrets)

## Quick Start

1. **Clone the repository**
   ```bash
   git clone https://github.com/your-org/kubernatics.git
   cd kubernatics
   ```

2. **Bootstrap the cluster**
   ```bash
   ./scripts/bootstrap-cluster.sh
   ```

3. **Deploy ArgoCD**
   ```bash
   kubectl apply -f gitops-pipeline/argocd/
   ```

4. **Deploy the application via GitOps**
   - ArgoCD will sync the application automatically
   - Access via ingress: `kubectl get ingress -n canary-demo`

## Detailed Setup

### 1. Cluster Prerequisites

Ensure your cluster has:
- Ingress controller (nginx recommended)
- Cert-manager for TLS
- Storage class for persistent volumes

### 2. Install Core Components

```bash
# Istio
istioctl install --set profile=demo

# ArgoCD
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# Prometheus Operator (via Helm)
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm install prometheus prometheus-community/kube-prometheus-stack
```

### 3. Deploy Application

```bash
# Apply ArgoCD application
kubectl apply -f gitops-pipeline/argocd/application-dev.yaml

# Watch sync status
kubectl get applications -n argocd
```

### 4. Access Services

```bash
# Application
kubectl get ingress -n canary-demo

# Monitoring
kubectl port-forward svc/prometheus-k8s 9090:9090 -n monitoring
kubectl port-forward svc/grafana 3000:3000 -n monitoring

# Logging
kubectl port-forward svc/kibana 5601:5601 -n canary-demo

# Tracing
kubectl port-forward svc/jaeger 16686:16686 -n canary-demo
```

## Canary Deployment Demo

1. **Deploy v1**
   ```bash
   kubectl apply -f service-mesh/istio/virtual-service-full-v2.yaml
   ```

2. **Trigger canary**
   ```bash
   kubectl apply -f service-mesh/istio/virtual-service-canary-50.yaml
   ```

3. **Monitor metrics**
   - Check Prometheus alerts for canary health
   - View traces in Jaeger

4. **Rollback if needed**
   ```bash
   kubectl apply -f service-mesh/istio/virtual-service-rollback.yaml
   ```

## Security Features

- **Sealed Secrets**: Encrypt secrets in Git
- **Network Policies**: Pod-to-pod traffic isolation
- **RBAC**: Least-privilege access control
- **Security Scanning**: Trivy integration in CI/CD

## Development

### Local Development

```bash
cd service-mesh/microservices/backend-v1
go run main.go
```

### Testing

```bash
cd gitops-pipeline/app
go test ./...
```

### CI/CD

- Push to `main` triggers build and deploy to dev
- Tag releases deploy to production
- Security scans run on every PR

## Troubleshooting

### Common Issues

1. **ArgoCD sync fails**
   - Check ArgoCD logs: `kubectl logs -n argocd deployment/argocd-server`
   - Verify Git credentials

2. **Istio sidecar injection**
   - Label namespace: `kubectl label namespace canary-demo istio-injection=enabled`

3. **Sealed Secrets not unsealing**
   - Check controller logs: `kubectl logs -n kube-system deployment/sealed-secrets-controller`
   - Verify public key: `kubeseal --fetch-cert`

### Logs and Monitoring

- Application logs: Kibana dashboard
- Metrics: Grafana dashboards
- Traces: Jaeger UI
- Alerts: Alertmanager

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make changes with tests
4. Submit a pull request

## License

MIT License - see LICENSE file for details.