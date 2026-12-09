resource "aws_kms_key" "loja" {
  description             = "Criptografia de logs, imagens, banco e Secrets do Kubernetes da loja"
  enable_key_rotation     = true
  deletion_window_in_days = 7

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AdministracaoPelaConta"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.atual.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "CloudWatchLogsCriptografaOsLogGroups"
        Effect    = "Allow"
        Principal = { Service = "logs.${var.regiao}.amazonaws.com" }
        Action    = ["kms:Encrypt*", "kms:Decrypt*", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]
        Resource  = "*"
        Condition = {
          ArnLike = { "kms:EncryptionContext:aws:logs:arn" = local.kms_logs_contexto }
        }
      },
    ]
  })

  tags = local.tags
}

resource "aws_kms_alias" "loja" {
  name          = "alias/${var.prefixo}-loja"
  target_key_id = aws_kms_key.loja.key_id
}
