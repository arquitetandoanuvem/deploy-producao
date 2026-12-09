resource "azurerm_user_assigned_identity" "aplicacao" {
  name                = "id-${var.prefixo}-loja-virtual-app-${var.regiao_abreviada}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "aplicacao" {
  name      = "loja-service-account"
  parent_id = azurerm_user_assigned_identity.aplicacao.id
  audience  = ["api://AzureADTokenExchange"]
  issuer    = azurerm_kubernetes_cluster.loja.oidc_issuer_url
  subject   = "system:serviceaccount:loja:loja"
}

resource "azurerm_role_assignment" "aplicacao_le_segredos" {
  scope                = azurerm_key_vault.loja.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.aplicacao.principal_id
}

resource "azurerm_private_dns_zone" "key_vault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = azurerm_resource_group.loja.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "key_vault" {
  name                  = "link-loja-virtual"
  resource_group_name   = azurerm_resource_group.loja.name
  private_dns_zone_name = azurerm_private_dns_zone.key_vault.name
  virtual_network_id    = azurerm_virtual_network.spoke.id
  tags                  = local.tags
}

resource "azurerm_private_endpoint" "key_vault" {
  name                = "pe-${var.prefixo}-loja-kv-${var.regiao_abreviada}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  subnet_id           = azurerm_subnet.dados.id
  tags                = local.tags

  private_service_connection {
    name                           = "kv-loja"
    private_connection_resource_id = azurerm_key_vault.loja.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "key-vault"
    private_dns_zone_ids = [azurerm_private_dns_zone.key_vault.id]
  }
}
