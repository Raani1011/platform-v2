#!/usr/bin/env bash
# Sets up the platform on minikube: secrets, ArgoCD, and the local app-of-apps.
set -euo pipefail
cd "$(dirname "$0")/.."

retry() { for i in 1 2 3; do "$@" && return 0; echo "   retry $i failed, trying again in 10s..."; sleep 10; done; return 1; }

echo ">> 1/4 Checking we are on minikube (never run this against EKS)"
[ "$(kubectl config current-context)" = "minikube" ] || { echo "STOP: current context is not minikube"; exit 1; }

echo ">> 2/4 Creating secrets (only if they do not exist yet)"
kubectl create namespace platform --dry-run=client -o yaml | kubectl apply -f -
kubectl get secret db-credentials -n platform > /dev/null 2>&1 || \
  kubectl create secret generic db-credentials -n platform \
    --from-literal=DB_USER=platform \
    --from-literal=DB_PASSWORD="$(openssl rand -hex 16)"
kubectl get secret jwt-secret -n platform > /dev/null 2>&1 || \
  kubectl create secret generic jwt-secret -n platform \
    --from-literal=JWT_SECRET="$(openssl rand -hex 32)"

echo ">> 3/4 Installing ArgoCD"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
retry kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait --for=condition=available deployment --all -n argocd --timeout=300s

echo ">> Installing kube-prometheus-stack (monitoring)"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts > /dev/null 2>&1 || true
retry helm repo update prometheus-community
retry helm upgrade --install monitoring prometheus-community/kube-prometheus-stack --version 96.9.1 -n monitoring --create-namespace \
  --set prometheus.prometheusSpec.podMonitorSelectorNilUsesHelmValues=false \
  --set prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues=false \
  --set prometheus.prometheusSpec.ruleSelectorNilUsesHelmValues=false \
  --set kubeControllerManager.enabled=false --set kubeScheduler.enabled=false --set kubeEtcd.enabled=false
kubectl wait --for=condition=Ready pods --all -n monitoring --timeout=5m || true

echo ">> Installing Tempo (distributed tracing)"
helm repo add grafana https://grafana.github.io/helm-charts > /dev/null 2>&1 || true
retry helm repo update grafana
retry helm upgrade --install tempo grafana/tempo --version 1.24.4 -n monitoring \
  --set tempo.receivers.otlp.protocols.http.endpoint=0.0.0.0:4318 \
  --set tempo.receivers.otlp.protocols.grpc.endpoint=0.0.0.0:4317

echo ">> Installing Kyverno (admission control)"
helm repo add kyverno https://kyverno.github.io/kyverno/ > /dev/null 2>&1 || true
retry helm repo update kyverno
retry helm upgrade --install kyverno kyverno/kyverno --version 3.10.0 -n kyverno --create-namespace --wait --timeout 5m

echo ">> 4/4 Handing ArgoCD the local root app"
kubectl apply -f gitops/argocd/root-local.yaml

echo ""
echo "Local bootstrap complete. Watch it come up with:"
echo "  kubectl get applications -n argocd"
echo "  kubectl get pods -n platform"
