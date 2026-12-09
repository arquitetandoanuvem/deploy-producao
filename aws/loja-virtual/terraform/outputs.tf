output "resource_group" {
  description = "Resource group da loja."
  value       = aws_resourcegroups_group.loja.name
}

output "regiao" {
  description = "Regiao da loja."
  value       = var.regiao
}

output "vpc" {
  description = "ID da VPC da loja."
  value       = aws_vpc.loja.id
}

output "cluster" {
  description = "Nome do cluster EKS."
  value       = aws_eks_cluster.loja.name
}

output "repositorio" {
  description = "URL do repositorio ECR."
  value       = aws_ecr_repository.loja.repository_url
}

output "banco_servidor" {
  description = "Endpoint de escrita do Aurora."
  value       = aws_rds_cluster.loja.endpoint
}

output "banco_usuario" {
  description = "Usuario mestre do Aurora."
  value       = aws_rds_cluster.loja.master_username
}

output "banco_nome" {
  description = "Nome do banco da loja."
  value       = aws_rds_cluster.loja.database_name
}

output "segredo_banco" {
  description = "ARN do segredo do Aurora no Secrets Manager."
  value       = one(aws_rds_cluster.loja.master_user_secret[*].secret_arn)
}

output "faixa_dados" {
  description = "Faixas das sub-redes de dados."
  value       = [for zona in local.zonas : local.sub_redes.dados[zona]]
}

output "faixas_publicas" {
  description = "Faixas das sub-redes publicas, onde fica o ALB."
  value       = [for zona in local.zonas : local.sub_redes.publica[zona]]
}

output "fontes_liberadas" {
  description = "CIDRs liberados no ALB, na API do cluster e no banco."
  value       = local.cidrs_liberados
}
