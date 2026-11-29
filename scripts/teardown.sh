#!/usr/bin/env bash
# The ALB is created by the Load Balancer Controller, not Terraform.
# It must be removed first, or `terraform destroy` gets stuck on the VPC.
set -uo pipefail
cd "$(dirname "$0")/.."

echo ">> 1/4 Stopping ArgoCD (so it does not recreate the Ingresses)"
kubectl delete applications --all -n argocd --ignore-not-found

echo ">> 2/4 Deleting Ingresses (the controller then deletes the ALB)"
kubectl delete ingress --all -A --ignore-not-found

echo ">> 3/4 Waiting for AWS to confirm the ALB is gone"
for i in $(seq 1 30); do
  n=$(aws elbv2 describe-load-balancers --query 'length(LoadBalancers)' --output text)
  if [ "$n" = "0" ]; then echo "   ALB gone"; break; fi
  echo "   still $n load balancer(s), waiting... ($i/30)"; sleep 10
done

echo ">> 4/4 terraform destroy (type yes when asked)"
terraform -chdir=terraform destroy
