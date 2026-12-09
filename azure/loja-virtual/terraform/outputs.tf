output "resource_group" {
  description = "Resource group da landing zone da loja."
  value       = azurerm_resource_group.loja.name
}

output "cluster" {
  description = "Nome do cluster AKS."
  value       = azurerm_kubernetes_cluster.loja.name
}

output "registro" {
  description = "Nome do Azure Container Registry."
  value       = azurerm_container_registry.loja.name
}

output "banco_servidor" {
  description = "FQDN do PostgreSQL; dentro do spoke ele resolve para o private endpoint."
  value       = azurerm_postgresql_flexible_server.loja.fqdn
}

output "banco_usuario" {
  description = "Usuário administrador do PostgreSQL."
  value       = azurerm_postgresql_flexible_server.loja.administrator_login
}

output "banco_nome" {
  description = "Banco da aplicação."
  value       = azurerm_postgresql_flexible_server_database.loja.name
}

output "key_vault" {
  description = "Key Vault com o segredo senha-banco."
  value       = azurerm_key_vault.loja.name
}

output "faixa_dados" {
  description = "Faixa da sub-rede de dados, usada na network policy da aplicação."
  value       = local.faixa_dados
}

output "ips_liberados" {
  description = "IPs que alcançam a loja, a API do cluster, o banco e o Key Vault."
  value       = local.cidrs_liberados
}

output "rotulo_dns" {
  description = "Rótulo DNS do IP público do gateway."
  value       = local.rotulo_dns
}

output "endereco_loja" {
  description = "Endereço HTTPS da loja."
  value       = "https://${local.fqdn_loja}"
}

output "identidade_aplicacao" {
  description = "Client ID da identidade gerenciada que a loja usa pela Workload Identity."
  value       = azurerm_user_assigned_identity.aplicacao.client_id
}

output "key_vault_url" {
  description = "Endereço do Key Vault, lido pela loja pelo private endpoint."
  value       = azurerm_key_vault.loja.vault_uri
}
