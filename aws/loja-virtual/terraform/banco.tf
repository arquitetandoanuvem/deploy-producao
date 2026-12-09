data "aws_rds_engine_version" "aurora" {
  engine  = "aurora-postgresql"
  version = var.versao_aurora
  latest  = true
}

resource "aws_db_subnet_group" "loja" {
  name       = "dbsnet-${var.prefixo}-loja"
  subnet_ids = [for s in aws_subnet.dados : s.id]

  tags = local.tags
}

resource "aws_security_group" "banco" {
  name        = "secgrp-${var.prefixo}-loja-banco-${var.regiao_abreviada}"
  description = "Aurora da loja: so os nos do cluster e os IPs liberados"
  vpc_id      = aws_vpc.loja.id

  tags = merge(local.tags, {
    Name = "secgrp-${var.prefixo}-loja-banco-${var.regiao_abreviada}"
  })
}

resource "aws_vpc_security_group_ingress_rule" "banco_nos" {
  security_group_id            = aws_security_group.banco.id
  referenced_security_group_id = aws_eks_cluster.loja.vpc_config[0].cluster_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "PostgreSQL a partir dos nos e pods do cluster"

  tags = local.tags
}

resource "aws_vpc_security_group_ingress_rule" "banco_ips" {
  for_each = toset(local.cidrs_liberados)

  security_group_id = aws_security_group.banco.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 5432
  to_port           = 5432
  description       = "PostgreSQL a partir de um IP liberado"

  tags = local.tags
}

resource "aws_rds_cluster_parameter_group" "loja" {
  name        = "cpg-${var.prefixo}-loja"
  family      = data.aws_rds_engine_version.aurora.parameter_group_family
  description = "Parametros do Aurora da loja"

  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }

  parameter {
    name  = "log_connections"
    value = "1"
  }

  parameter {
    name  = "log_disconnections"
    value = "1"
  }

  parameter {
    name  = "log_statement"
    value = "ddl"
  }

  parameter {
    name  = "log_min_duration_statement"
    value = "1000"
  }

  tags = local.tags
}

resource "aws_rds_cluster" "loja" {
  #checkov:skip=CKV_AWS_139:Demonstracao destruida ao fim de cada aula
  #checkov:skip=CKV2_AWS_8:Demonstracao sem dados reais, sem plano do AWS Backup
  cluster_identifier                  = local.nome_banco
  engine                              = "aurora-postgresql"
  engine_mode                         = "provisioned"
  engine_version                      = data.aws_rds_engine_version.aurora.version_actual
  database_name                       = "loja"
  master_username                     = "lojaadmin"
  manage_master_user_password         = true
  db_subnet_group_name                = aws_db_subnet_group.loja.name
  vpc_security_group_ids              = [aws_security_group.banco.id]
  db_cluster_parameter_group_name     = aws_rds_cluster_parameter_group.loja.name
  storage_encrypted                   = true
  kms_key_id                          = aws_kms_key.loja.arn
  iam_database_authentication_enabled = true
  enabled_cloudwatch_logs_exports     = ["postgresql"]
  backup_retention_period             = 1
  copy_tags_to_snapshot               = true
  deletion_protection                 = false
  skip_final_snapshot                 = true
  apply_immediately                   = true

  serverlessv2_scaling_configuration {
    min_capacity             = 0
    max_capacity             = 2
    seconds_until_auto_pause = 600
  }

  tags = local.tags

  depends_on = [aws_cloudwatch_log_group.banco]
}

resource "aws_rds_cluster_instance" "loja" {
  #checkov:skip=CKV_AWS_17:Acesso publico limitado ao IP do CloudShell e ao IP liberado pelo security group
  #checkov:skip=CKV_AWS_118:Enhanced monitoring dispensado por custo; Performance Insights ligado
  count = 1

  identifier                            = "${local.nome_banco}-1"
  cluster_identifier                    = aws_rds_cluster.loja.id
  instance_class                        = "db.serverless"
  engine                                = aws_rds_cluster.loja.engine
  engine_version                        = aws_rds_cluster.loja.engine_version
  publicly_accessible                   = true
  auto_minor_version_upgrade            = true
  performance_insights_enabled          = true
  performance_insights_kms_key_id       = aws_kms_key.loja.arn
  performance_insights_retention_period = 7

  tags = local.tags

  depends_on = [aws_route_table_association.publica]
}
