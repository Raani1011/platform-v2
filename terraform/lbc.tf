# IAM role for the AWS Load Balancer Controller (IRSA).
# Only the controller's service account in kube-system can assume it.
module "lbc_irsa" {
  #checkov:skip=CKV_TF_1:Pinned to an exact registry version; git commit hashes would make upgrades much harder to read and review
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "5.60.0"

  role_name                              = "${var.project}-lbc"
  attach_load_balancer_controller_policy = true

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-load-balancer-controller"]
    }
  }
}
