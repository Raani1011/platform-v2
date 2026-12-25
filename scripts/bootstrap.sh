#!/usr/bin/env bash
# Run after `terraform apply`. Sets up secrets, the database, the load balancer controller and ArgoCD.
set -euo pipefail
cd "$(dirname "$0")/.."

TF="terraform -chdir=terraform"
REGION=ap-south-1
ESO_VERSION=2.15.0
CLUSTER=$($TF output -raw cluster_name)

retry() { for i in 1 2 3; do "$@" && return 0; echo "   retry $i failed, trying again in 10s..."; sleep 10; done; return 1; }

echo ">> 1/7 Connecting kubectl to $CLUSTER"
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER"

echo ">> 2/7 Installing External Secrets Operator"
if [ ! -f /tmp/eso-chart.tgz ]; then
  curl -fL --retry 5 --retry-delay 3 --connect-timeout 20 -o /tmp/eso-chart.tgz \
    "https://github.com/external-secrets/external-secrets/releases/download/helm-chart-${ESO_VERSION}/external-secrets-${ESO_VERSION}.tgz"
fi
helm upgrade --install external-secrets /tmp/eso-chart.tgz \
  -n external-secrets --create-namespace \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="$($TF output -raw eso_role_arn)" \
  --wait --timeout 5m

echo ">> 3/7 Syncing secrets from AWS Secrets Manager"
kubectl create namespace platform --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f gitops/secrets/cluster-secret-store.yaml
export RDS_SECRET_ARN=$($TF output -raw rds_master_secret_arn)
envsubst < gitops/secrets/external-secrets.yaml | kubectl apply -f -
kubectl wait --for=condition=Ready externalsecret/db-credentials externalsecret/jwt-secret -n platform --timeout=120s

echo ">> 4/7 Creating notes_db on RDS"
export RDS_HOST=$($TF output -raw rds_endpoint)
kubectl delete job create-notes-db -n platform --ignore-not-found
envsubst < gitops/jobs/create-notes-db.yaml | kubectl apply -f -
kubectl wait --for=condition=complete job/create-notes-db -n platform --timeout=180s

echo ">> 5/7 Installing AWS Load Balancer Controller"
helm repo add eks https://aws.github.io/eks-charts > /dev/null 2>&1 || true
retry helm repo update eks
retry helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName="$CLUSTER" \
  --set region="$REGION" \
  --set vpcId="$($TF output -raw vpc_id)" \
  --set serviceAccount.create=true \
  --set serviceAccount.name=aws-load-balancer-controller \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"="$($TF output -raw lbc_role_arn)" \
  --wait --timeout 5m

echo ">> 6/7 Installing ArgoCD"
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

echo ">> 7/7 Handing ArgoCD the root app (app-of-apps)"
kubectl apply -f gitops/argocd/root-app.yaml

echo ""
echo "Bootstrap complete. DB host check (these two must match):"
echo "  Terraform output : $RDS_HOST"
echo "  Values file      : $(grep DB_HOST gitops/values/users-service.yaml | awk '{print $2}')"
