data "aws_availability_zones" "available" {
  #checkov:skip=CKV_AWS_394:Only the first 2 AZs are used via slice(), so a newly added AZ cannot change the layout
  state = "available"
}

locals {
  azs          = slice(data.aws_availability_zones.available.names, 0, 2)
  cluster_name = "${var.project}-eks"
}

module "vpc" {
  #checkov:skip=CKV_TF_1:Pinned to an exact registry version; git commit hashes would make upgrades much harder to read and review
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.21.0"

  name = "${var.project}-vpc"
  cidr = "10.0.0.0/16"
  azs  = local.azs

  public_subnets   = ["10.0.1.0/24", "10.0.2.0/24"]
  private_subnets  = ["10.0.11.0/24", "10.0.12.0/24"]
  database_subnets = ["10.0.21.0/24", "10.0.22.0/24"]

  create_database_subnet_group = true

  enable_nat_gateway   = true
  single_nat_gateway   = true
  enable_dns_hostnames = true

  # Tags the AWS Load Balancer Controller looks for (used on Day 7)
  public_subnet_tags  = { "kubernetes.io/role/elb" = 1 }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = 1 }
}
