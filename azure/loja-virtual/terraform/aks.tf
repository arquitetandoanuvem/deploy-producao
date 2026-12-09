resource "azurerm_user_assigned_identity" "cluster" {
  name                = "id-${var.prefixo}-loja-virtual-cluster-${var.regiao_abreviada}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  tags                = local.tags
}

resource "azurerm_user_assigned_identity" "kubelet" {
  name                = "id-${var.prefixo}-loja-virtual-kubelet-${var.regiao_abreviada}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "cluster_opera_kubelet" {
  scope                = azurerm_user_assigned_identity.kubelet.id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
}

resource "azurerm_role_assignment" "aks_rede" {
  scope                = azurerm_subnet.aks.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
}

resource "azurerm_kubernetes_cluster" "loja" {
  name                = "aks-${local.nome}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  dns_prefix          = "aks-${var.prefixo}-loja"
  node_resource_group = "rg-${var.prefixo}-loja-virtual-nos-${var.regiao_abreviada}"
  sku_tier            = "Free"

  oidc_issuer_enabled       = true
  workload_identity_enabled = true
  local_account_disabled    = true

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled     = true
    tenant_id              = data.azurerm_client_config.atual.tenant_id
    admin_group_object_ids = var.grupos_admin_cluster
  }

  default_node_pool {
    name                         = "sistema"
    vm_size                      = var.tamanho_no
    node_count                   = var.quantidade_nos
    vnet_subnet_id               = azurerm_subnet.aks.id
    os_disk_type                 = "Managed"
    os_disk_size_gb              = 64
    only_critical_addons_enabled = false
    temporary_name_for_rotation  = "temporario"
    tags                         = local.tags

    upgrade_settings {
      max_surge = "10%"
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.cluster.id]
  }

  kubelet_identity {
    client_id                 = azurerm_user_assigned_identity.kubelet.client_id
    object_id                 = azurerm_user_assigned_identity.kubelet.principal_id
    user_assigned_identity_id = azurerm_user_assigned_identity.kubelet.id
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    pod_cidr            = "192.168.0.0/16"
    service_cidr        = "172.16.0.0/16"
    dns_service_ip      = "172.16.0.10"
    load_balancer_sku   = "standard"
    outbound_type       = "loadBalancer"
  }

  api_server_access_profile {
    authorized_ip_ranges = local.cidrs_liberados
  }

  oms_agent {
    log_analytics_workspace_id      = data.azurerm_log_analytics_workspace.seguranca.id
    msi_auth_for_monitoring_enabled = true
  }

  tags = local.tags

  depends_on = [azurerm_role_assignment.cluster_opera_kubelet, azurerm_role_assignment.aks_rede]
}

resource "azapi_update_resource" "gateway_api" {
  type        = "Microsoft.ContainerService/managedClusters@2026-03-01"
  resource_id = azurerm_kubernetes_cluster.loja.id

  body = {
    properties = {
      ingressProfile = {
        gatewayAPI = {
          installation = "Standard"
        }
        webAppRouting = {
          gatewayAPIImplementations = {
            appRoutingIstio = {
              mode = "Enabled"
            }
          }
        }
      }
    }
  }

  lifecycle {
    replace_triggered_by = [azurerm_kubernetes_cluster.loja]
  }
}

resource "azurerm_container_registry" "loja" {
  name                = "acrarqnuvemloja${random_string.sufixo.result}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.tags
}

resource "azurerm_role_assignment" "aks_acr_pull" {
  scope                = azurerm_container_registry.loja.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.kubelet.principal_id
}

resource "azurerm_role_assignment" "cluster_admin_quem_implanta" {
  scope                = azurerm_kubernetes_cluster.loja.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.atual.object_id
}

resource "azurerm_role_assignment" "cluster_usuario_quem_implanta" {
  scope                = azurerm_kubernetes_cluster.loja.id
  role_definition_name = "Azure Kubernetes Service Cluster User Role"
  principal_id         = data.azurerm_client_config.atual.object_id
}
