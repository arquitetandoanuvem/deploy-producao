resource "random_password" "banco" {
  length  = 32
  special = false
}

resource "azurerm_postgresql_flexible_server" "loja" {
  name                          = "psql-${var.prefixo}-loja-${var.regiao_abreviada}"
  resource_group_name           = azurerm_resource_group.loja.name
  location                      = azurerm_resource_group.loja.location
  version                       = "16"
  sku_name                      = "B_Standard_B1ms"
  storage_mb                    = 32768
  backup_retention_days         = 7
  administrator_login           = "lojaadmin"
  administrator_password        = random_password.banco.result
  public_network_access_enabled = true
  tags                          = local.tags

  authentication {
    password_auth_enabled         = true
    active_directory_auth_enabled = false
  }

  lifecycle {
    ignore_changes = [zone]
  }
}

resource "azurerm_postgresql_flexible_server_database" "loja" {
  name      = "loja"
  server_id = azurerm_postgresql_flexible_server.loja.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

resource "azurerm_postgresql_flexible_server_firewall_rule" "ip" {
  for_each = { for indice, ip in local.ips_liberados : (indice == 0 ? "ip-cloud-shell" : "ip-liberado") => ip }

  name             = each.key
  server_id        = azurerm_postgresql_flexible_server.loja.id
  start_ip_address = each.value
  end_ip_address   = each.value
}

resource "azurerm_private_dns_zone" "postgres" {
  name                = "privatelink.postgres.database.azure.com"
  resource_group_name = azurerm_resource_group.loja.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "postgres" {
  name                  = "link-loja-virtual"
  resource_group_name   = azurerm_resource_group.loja.name
  private_dns_zone_name = azurerm_private_dns_zone.postgres.name
  virtual_network_id    = azurerm_virtual_network.spoke.id
  tags                  = local.tags
}

resource "azurerm_private_endpoint" "postgres" {
  name                = "pe-${var.prefixo}-loja-psql-${var.regiao_abreviada}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  subnet_id           = azurerm_subnet.dados.id
  tags                = local.tags

  private_service_connection {
    name                           = "psql-loja"
    private_connection_resource_id = azurerm_postgresql_flexible_server.loja.id
    subresource_names              = ["postgresqlServer"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "postgres"
    private_dns_zone_ids = [azurerm_private_dns_zone.postgres.id]
  }
}
