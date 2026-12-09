resource "azurerm_log_analytics_workspace" "seguranca" {
  name                = "log-${var.prefixo}-seguranca-${var.regiao_abreviada}"
  resource_group_name = azurerm_resource_group.area["seguranca"].name
  location            = azurerm_resource_group.area["seguranca"].location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  daily_quota_gb      = var.cota_diaria_logs_gb

  tags = merge(local.tags_padrao, {
    Area = "seguranca"
  })
}

resource "azurerm_monitor_diagnostic_setting" "activity_log" {
  name                       = "${var.prefixo}-activity-log"
  target_resource_id         = data.azurerm_subscription.atual.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.seguranca.id

  enabled_log {
    category = "Administrative"
  }

  enabled_log {
    category = "Security"
  }

  enabled_log {
    category = "Policy"
  }
}
