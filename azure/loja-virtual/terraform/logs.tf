resource "azurerm_monitor_diagnostic_setting" "aks" {
  name                           = "logs-para-seguranca"
  target_resource_id             = azurerm_kubernetes_cluster.loja.id
  log_analytics_workspace_id     = data.azurerm_log_analytics_workspace.seguranca.id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category = "kube-audit-admin"
  }
}

resource "azurerm_monitor_diagnostic_setting" "postgres" {
  name                       = "logs-para-seguranca"
  target_resource_id         = azurerm_postgresql_flexible_server.loja.id
  log_analytics_workspace_id = data.azurerm_log_analytics_workspace.seguranca.id

  enabled_log {
    category = "PostgreSQLLogs"
  }
}

resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  name                       = "logs-para-seguranca"
  target_resource_id         = azurerm_key_vault.loja.id
  log_analytics_workspace_id = data.azurerm_log_analytics_workspace.seguranca.id

  enabled_log {
    category = "AuditEvent"
  }
}

resource "azurerm_monitor_data_collection_rule" "container_insights" {
  name                = "MSCI-${var.regiao}-aks-${local.nome}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  tags                = local.tags

  destinations {
    log_analytics {
      workspace_resource_id = data.azurerm_log_analytics_workspace.seguranca.id
      name                  = "seguranca"
    }
  }

  data_flow {
    streams      = ["Microsoft-ContainerLogV2", "Microsoft-KubeEvents", "Microsoft-KubePodInventory"]
    destinations = ["seguranca"]
  }

  data_sources {
    extension {
      name           = "ContainerInsightsExtension"
      extension_name = "ContainerInsights"
      streams        = ["Microsoft-ContainerLogV2", "Microsoft-KubeEvents", "Microsoft-KubePodInventory"]
      extension_json = jsonencode({
        dataCollectionSettings = {
          interval               = "1m"
          namespaceFilteringMode = "Off"
          enableContainerLogV2   = true
        }
      })
    }
  }
}

resource "azurerm_monitor_data_collection_rule_association" "container_insights" {
  name                    = "ContainerInsightsExtension"
  target_resource_id      = azurerm_kubernetes_cluster.loja.id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.container_insights.id
}
