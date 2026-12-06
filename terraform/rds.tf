resource "aws_security_group" "rds" {
  name        = "${var.project}-rds-sg"
  description = "Allow PostgreSQL only from EKS worker nodes"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "PostgreSQL from EKS nodes"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [module.eks.node_security_group_id]
  }

  # No egress rules on purpose: the database only answers incoming connections
  # (replies are allowed automatically) and never needs to call out.
}

resource "aws_db_instance" "postgres" {
  #checkov:skip=CKV_AWS_157:Multi-AZ doubles cost; single AZ is acceptable for a short-lived learning environment
  #checkov:skip=CKV_AWS_293:Deletion protection would block the scripted teardown run at the end of every session
  #checkov:skip=CKV_AWS_118:Enhanced monitoring is a paid add-on; observability is handled by Prometheus (Week 3)
  #checkov:skip=CKV_AWS_353:Performance Insights not needed for a short-lived demo database
  #checkov:skip=CKV_AWS_129:CloudWatch log groups created by RDS survive terraform destroy and would keep costing money
  #checkov:skip=CKV2_AWS_30:Query logging requires CloudWatch log export, skipped for the same teardown reason
  #checkov:skip=CKV_AWS_161:App authenticates with a password delivered from Secrets Manager via ESO, not IAM auth
  identifier     = "${var.project}-postgres"
  engine         = "postgres"
  engine_version = "17"
  instance_class = var.db_instance_class

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name                     = "users_db"
  username                    = "platform"
  manage_master_user_password = true

  db_subnet_group_name   = module.vpc.database_subnet_group_name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false
  multi_az               = false

  # Free security hygiene
  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true
  backup_retention_period    = 1

  # Learning setup: automated backups are deleted with the instance, no final snapshot
  skip_final_snapshot = true
  deletion_protection = false
  apply_immediately   = true
}
