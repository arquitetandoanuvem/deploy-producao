resource "aws_cloudwatch_log_group" "eks" {
  #checkov:skip=CKV_AWS_338:Retencao de 30 dias decidida para a demonstracao
  name              = "/aws/eks/${local.nome_cluster}/cluster"
  retention_in_days = 30
  kms_key_id        = aws_kms_key.loja.arn

  tags = local.tags_logs
}

resource "aws_cloudwatch_log_group" "banco" {
  #checkov:skip=CKV_AWS_338:Retencao de 30 dias decidida para a demonstracao
  name              = "/aws/rds/cluster/${local.nome_banco}/postgresql"
  retention_in_days = 30
  kms_key_id        = aws_kms_key.loja.arn

  tags = local.tags_logs
}

resource "aws_cloudwatch_log_group" "conteineres" {
  #checkov:skip=CKV_AWS_338:Retencao de 30 dias decidida para a demonstracao
  for_each = toset(["application", "dataplane", "host", "performance"])

  name              = "/aws/containerinsights/${local.nome_cluster}/${each.value}"
  retention_in_days = 30
  kms_key_id        = aws_kms_key.loja.arn

  tags = local.tags_logs
}

resource "aws_cloudwatch_log_group" "fluxo" {
  #checkov:skip=CKV_AWS_338:Retencao de 30 dias decidida para a demonstracao
  name              = "/aws/vpc/${var.prefixo}-loja-virtual/rejeitados"
  retention_in_days = 30
  kms_key_id        = aws_kms_key.loja.arn

  tags = local.tags_logs
}
