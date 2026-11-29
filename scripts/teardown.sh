#!/usr/bin/env bash
# The ALB is created by the Load Balancer Controller, not Terraform.
# It must be fully removed first, or `terraform destroy` gets stuck on the VPC.
set -uo pipefail
cd "$(dirname "$0")/.."

VPC_ID=$(terraform -chdir=terraform output -raw vpc_id)
lb_count() { aws elbv2 describe-load-balancers --query "length(LoadBalancers[?VpcId=='$VPC_ID'])" --output text; }

echo ">> 1/5 Stopping ArgoCD (so it does not recreate the Ingresses)"
kubectl delete applications --all -n argocd --ignore-not-found --timeout=60s

echo ">> 2/5 Deleting Ingresses (the controller should then delete the ALB)"
kubectl delete ingress --all -A --ignore-not-found --timeout=120s

echo ">> 3/5 Waiting up to 3 minutes for the controller to remove the ALB"
for i in $(seq 1 18); do
  [ "$(lb_count)" = "0" ] && echo "   ALB gone" && break
  echo "   still there... ($i/18)"; sleep 10
done

if [ "$(lb_count)" != "0" ]; then
  echo "   Controller did not remove it. Deleting the ALB directly in AWS..."
  for lb in $(aws elbv2 describe-load-balancers --query "LoadBalancers[?VpcId=='$VPC_ID'].LoadBalancerArn" --output text); do
    aws elbv2 delete-load-balancer --load-balancer-arn "$lb"
    aws elbv2 wait load-balancers-deleted --load-balancer-arns "$lb"
  done
  for tg in $(aws elbv2 describe-target-groups --query "TargetGroups[?VpcId=='$VPC_ID'].TargetGroupArn" --output text); do
    aws elbv2 delete-target-group --target-group-arn "$tg"
  done
fi

echo ">> 4/5 Waiting for ALB network interfaces to be released, then removing controller security groups"
for i in $(seq 1 18); do
  n=$(aws ec2 describe-network-interfaces --filters Name=vpc-id,Values="$VPC_ID" Name=description,Values="ELB *" --query 'length(NetworkInterfaces)' --output text)
  [ "$n" = "0" ] && echo "   interfaces released" && break
  echo "   $n interface(s) left... ($i/18)"; sleep 10
done
for pass in 1 2; do
  for sg in $(aws ec2 describe-security-groups --filters Name=vpc-id,Values="$VPC_ID" --query 'SecurityGroups[?starts_with(GroupName, `k8s-`)].GroupId' --output text); do
    aws ec2 delete-security-group --group-id "$sg" 2>/dev/null && echo "   deleted $sg"
  done
done

if [ "$(lb_count)" != "0" ]; then
  echo "STOP: a load balancer still exists. Not running terraform destroy."
  exit 1
fi

echo ">> 5/5 terraform destroy (type yes when asked)"
terraform -chdir=terraform destroy
