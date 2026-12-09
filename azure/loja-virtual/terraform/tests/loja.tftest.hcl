mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      subscription_id = "00000000-0000-0000-0000-000000000000"
    }
  }

  mock_data "azurerm_virtual_network" {
    defaults = {
      id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-arquitetandoanuvem-conectividade-brs/providers/Microsoft.Network/virtualNetworks/vnet-arquitetandoanuvem-hub-brs"
      address_space = ["10.0.0.0/16"]
    }
  }

  mock_data "azurerm_log_analytics_workspace" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-arquitetandoanuvem-seguranca-brs/providers/Microsoft.OperationalInsights/workspaces/log-arquitetandoanuvem-seguranca-brs"
    }
  }
}

mock_provider "azapi" {}
mock_provider "random" {}
mock_provider "time" {}

variables {
  ip_cloud_shell = "203.0.113.10"
  ip_liberado    = "198.51.100.20"
}

run "cria_a_landing_zone_da_aplicacao" {
  command = plan

  assert {
    condition     = azurerm_resource_group.loja.name == "rg-arquitetandoanuvem-loja-virtual-brs"
    error_message = "O resource group da loja precisa se chamar rg-arquitetandoanuvem-loja-virtual-brs."
  }

  assert {
    condition     = azurerm_resource_group.loja.location == "brazilsouth"
    error_message = "A loja precisa ficar em brazilsouth, a regiao permitida pela plataforma."
  }

  assert {
    condition     = alltrue([for tag in ["LandingZone", "CentroCusto", "Ambiente"] : lookup(azurerm_resource_group.loja.tags, tag, "") != ""])
    error_message = "O resource group da loja precisa das tags obrigatorias da plataforma."
  }

  assert {
    condition     = azurerm_resource_group.loja.tags["LandingZone"] == "loja-virtual"
    error_message = "A tag LandingZone da loja precisa ser loja-virtual."
  }
}

run "spoke_dedicado_ligado_ao_hub" {
  command = plan

  assert {
    condition     = azurerm_virtual_network.spoke.name == "vnet-arquitetandoanuvem-loja-virtual-brs"
    error_message = "O spoke precisa se chamar vnet-arquitetandoanuvem-loja-virtual-brs."
  }

  assert {
    condition     = tolist(azurerm_virtual_network.spoke.address_space) == tolist(["10.2.0.0/16"])
    error_message = "O spoke loja-virtual precisa usar 10.2.0.0/16."
  }

  assert {
    condition     = tolist(azurerm_subnet.aks.address_prefixes) == tolist(["10.2.0.0/22"]) && tolist(azurerm_subnet.dados.address_prefixes) == tolist(["10.2.4.0/24"])
    error_message = "As sub-redes precisam ser snet-aks 10.2.0.0/22 e snet-dados 10.2.4.0/24."
  }

  assert {
    condition     = azurerm_virtual_network_peering.hub_para_spoke.resource_group_name == "rg-arquitetandoanuvem-conectividade-brs" && azurerm_virtual_network_peering.hub_para_spoke.virtual_network_name == "vnet-arquitetandoanuvem-hub-brs"
    error_message = "O peering do hub para o spoke precisa ficar na VNet do hub, no RG de conectividade."
  }

  assert {
    condition     = azurerm_virtual_network_peering.spoke_para_hub.remote_virtual_network_id == data.azurerm_virtual_network.hub.id
    error_message = "O spoke precisa ter peering com o hub da plataforma."
  }
}

run "aks_com_cilium_nos_minimos_e_api_restrita" {
  command = plan

  assert {
    condition     = azurerm_kubernetes_cluster.loja.name == "aks-arquitetandoanuvem-loja-virtual-brs"
    error_message = "O cluster precisa se chamar aks-arquitetandoanuvem-loja-virtual-brs."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.loja.default_node_pool[0].node_count == 2 && azurerm_kubernetes_cluster.loja.default_node_pool[0].vm_size == "Standard_B2ms"
    error_message = "O cluster precisa de 2 nos Standard_B2ms, o menor tamanho que comporta o Istio gerenciado."
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster.loja.network_profile[0].network_plugin == "azure" &&
      azurerm_kubernetes_cluster.loja.network_profile[0].network_plugin_mode == "overlay" &&
      azurerm_kubernetes_cluster.loja.network_profile[0].network_data_plane == "cilium" &&
      azurerm_kubernetes_cluster.loja.network_profile[0].network_policy == "cilium"
    )
    error_message = "A rede do cluster precisa ser Azure CNI Overlay com Cilium como data plane e network policy."
  }

  assert {
    condition     = toset(azurerm_kubernetes_cluster.loja.api_server_access_profile[0].authorized_ip_ranges) == toset(["203.0.113.10/32", "198.51.100.20/32"])
    error_message = "A API do cluster so pode aceitar o IP do Cloud Shell e o IP liberado."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.loja.oidc_issuer_enabled && azurerm_kubernetes_cluster.loja.workload_identity_enabled
    error_message = "O cluster precisa de OIDC e Workload Identity."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.loja.identity[0].type == "UserAssigned" && azurerm_user_assigned_identity.kubelet.resource_group_name == "rg-arquitetandoanuvem-loja-virtual-brs"
    error_message = "O cluster e o kubelet precisam de identidades gerenciadas proprias, no RG da loja."
  }

  assert {
    condition     = azurerm_role_assignment.aks_acr_pull.role_definition_name == "AcrPull" && azurerm_role_assignment.cluster_opera_kubelet.role_definition_name == "Managed Identity Operator"
    error_message = "O kubelet precisa de AcrPull no registro e o cluster precisa operar a identidade do kubelet."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.loja.tags["LandingZone"] == "loja-virtual"
    error_message = "O cluster precisa da tag LandingZone, herdada pelo resource group dos nos."
  }
}

run "api_do_cluster_so_com_entra_id" {
  command = plan

  assert {
    condition     = azurerm_kubernetes_cluster.loja.local_account_disabled
    error_message = "As contas locais do Kubernetes precisam estar desligadas."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.loja.azure_active_directory_role_based_access_control[0].azure_rbac_enabled
    error_message = "A API do cluster precisa usar o Entra ID com Azure RBAC."
  }

  assert {
    condition     = azurerm_role_assignment.cluster_admin_quem_implanta.role_definition_name == "Azure Kubernetes Service RBAC Cluster Admin" && azurerm_role_assignment.cluster_admin_quem_implanta.principal_id == "00000000-0000-0000-0000-000000000002"
    error_message = "Quem implanta precisa do papel Azure Kubernetes Service RBAC Cluster Admin no cluster."
  }
}

run "aplicacao_usa_workload_identity" {
  command = plan

  assert {
    condition     = azurerm_federated_identity_credential.aplicacao.subject == "system:serviceaccount:loja:loja"
    error_message = "A credencial federada precisa ser da service account loja, no namespace loja."
  }

  assert {
    condition     = tolist(azurerm_federated_identity_credential.aplicacao.audience) == tolist(["api://AzureADTokenExchange"])
    error_message = "A credencial federada precisa da audiencia api://AzureADTokenExchange."
  }

  assert {
    condition     = azurerm_role_assignment.aplicacao_le_segredos.role_definition_name == "Key Vault Secrets User"
    error_message = "A identidade da aplicacao so pode ler segredos no Key Vault."
  }

  assert {
    condition     = azurerm_private_endpoint.key_vault.private_service_connection[0].subresource_names == tolist(["vault"]) && azurerm_private_dns_zone.key_vault.name == "privatelink.vaultcore.azure.net"
    error_message = "Os pods precisam chegar ao Key Vault por private endpoint."
  }

  assert {
    condition = anytrue([
      for regra in azurerm_network_security_group.dados.security_rule : regra.access == "Allow" && regra.destination_port_range == "443" && regra.source_address_prefix == "10.2.0.0/22"
    ])
    error_message = "O NSG de dados precisa aceitar HTTPS vindo do AKS, para o private endpoint do Key Vault."
  }
}

run "gateway_api_gerenciado_pelo_aks" {
  command = plan

  assert {
    condition     = azapi_update_resource.gateway_api.body.properties.ingressProfile.gatewayAPI.installation == "Standard"
    error_message = "O Gateway API gerenciado precisa estar instalado."
  }

  assert {
    condition     = azapi_update_resource.gateway_api.body.properties.ingressProfile.webAppRouting.gatewayAPIImplementations.appRoutingIstio.mode == "Enabled"
    error_message = "O gateway precisa ser o app routing com Istio do AKS."
  }
}

run "nsg_libera_http_so_para_os_dois_ips" {
  command = plan

  assert {
    condition = toset(one([
      for regra in azurerm_network_security_group.aks.security_rule : regra.source_address_prefixes if regra.name == "permite-http-ips-liberados"
    ])) == toset(["203.0.113.10/32", "198.51.100.20/32"])
    error_message = "A porta 80 so pode ser liberada para os dois IPs."
  }

  assert {
    condition = toset(one([
      for regra in azurerm_network_security_group.aks.security_rule : regra.destination_port_ranges if regra.name == "permite-http-ips-liberados"
    ])) == toset(["80", "443"])
    error_message = "Os dois IPs precisam alcancar o gateway nas portas 80 (redirecionamento) e 443 (HTTPS)."
  }

  assert {
    condition = alltrue([
      for nsg in [azurerm_network_security_group.aks, azurerm_network_security_group.dados] :
      anytrue([for regra in nsg.security_rule : regra.access == "Deny" && regra.source_address_prefix == "Internet" && regra.direction == "Inbound"])
    ])
    error_message = "Os NSGs da loja precisam negar a entrada vinda da internet."
  }

  assert {
    condition = anytrue([
      for regra in azurerm_network_security_group.aks.security_rule :
      regra.access == "Allow" && regra.source_address_prefix == "AzureLoadBalancer" && regra.direction == "Inbound" && regra.priority < 4000
    ])
    error_message = "As sondas do load balancer precisam ser liberadas antes da regra que nega a internet, senao os nos ficam fora do ar."
  }
}

run "postgres_minimo_sem_replica_e_fechado" {
  command = plan

  assert {
    condition     = azurerm_postgresql_flexible_server.loja.sku_name == "B_Standard_B1ms" && azurerm_postgresql_flexible_server.loja.version == "16"
    error_message = "O banco precisa ser PostgreSQL 16 Burstable B1ms."
  }

  assert {
    condition     = azurerm_postgresql_flexible_server.loja.name == "psql-arquitetandoanuvem-loja-brs"
    error_message = "O banco precisa se chamar psql-arquitetandoanuvem-loja-brs."
  }

  assert {
    condition = toset([
      for regra in azurerm_postgresql_flexible_server_firewall_rule.ip : "${regra.start_ip_address}-${regra.end_ip_address}"
    ]) == toset(["203.0.113.10-203.0.113.10", "198.51.100.20-198.51.100.20"])
    error_message = "O firewall do banco so pode liberar o IP do Cloud Shell e o IP liberado, um endereco por regra."
  }

  assert {
    condition     = azurerm_private_endpoint.postgres.private_service_connection[0].subresource_names == tolist(["postgresqlServer"])
    error_message = "A aplicacao precisa chegar ao banco por private endpoint."
  }

  assert {
    condition     = azurerm_private_dns_zone.postgres.name == "privatelink.postgres.database.azure.com"
    error_message = "O private endpoint precisa da zona DNS privada do PostgreSQL."
  }
}

run "senha_do_banco_no_key_vault_fechado" {
  command = plan

  assert {
    condition     = azurerm_key_vault.loja.resource_group_name == "rg-arquitetandoanuvem-loja-virtual-brs"
    error_message = "O Key Vault precisa ficar no RG da loja."
  }

  assert {
    condition     = azurerm_key_vault.loja.rbac_authorization_enabled
    error_message = "O Key Vault precisa usar RBAC, sem access policies."
  }

  assert {
    condition = (
      azurerm_key_vault.loja.network_acls[0].default_action == "Deny" &&
      toset(azurerm_key_vault.loja.network_acls[0].ip_rules) == toset(["203.0.113.10/32", "198.51.100.20/32"])
    )
    error_message = "O Key Vault so pode aceitar o IP do Cloud Shell e o IP liberado."
  }

  assert {
    condition     = azurerm_key_vault_secret.senha_banco.name == "senha-banco"
    error_message = "A senha do banco precisa ficar no segredo senha-banco."
  }
}

run "certificado_https_no_key_vault" {
  command = plan

  assert {
    condition     = azurerm_key_vault_certificate.loja_tls.name == "loja-tls"
    error_message = "O certificado HTTPS precisa se chamar loja-tls no Key Vault."
  }

  assert {
    condition     = azurerm_key_vault_certificate.loja_tls.certificate_policy[0].issuer_parameters[0].name == "Self"
    error_message = "Sem dominio proprio, o certificado precisa ser autoassinado pelo Key Vault."
  }

  assert {
    condition     = azurerm_key_vault_certificate.loja_tls.certificate_policy[0].secret_properties[0].content_type == "application/x-pem-file"
    error_message = "O certificado precisa sair em PEM, o formato do Secret TLS do Kubernetes."
  }

  assert {
    condition     = azurerm_key_vault_certificate.loja_tls.certificate_policy[0].key_properties[0].key_size >= 2048
    error_message = "A chave do certificado precisa ter pelo menos 2048 bits."
  }

  assert {
    condition     = contains(azurerm_key_vault_certificate.loja_tls.certificate_policy[0].x509_certificate_properties[0].extended_key_usage, "1.3.6.1.5.5.7.3.1")
    error_message = "O certificado precisa servir para autenticar servidor (TLS)."
  }
}

run "logs_vao_para_o_rg_de_seguranca" {
  command = plan

  assert {
    condition = alltrue([
      for diagnostico in [azurerm_monitor_diagnostic_setting.aks, azurerm_monitor_diagnostic_setting.postgres, azurerm_monitor_diagnostic_setting.key_vault] :
      diagnostico.log_analytics_workspace_id == data.azurerm_log_analytics_workspace.seguranca.id
    ])
    error_message = "Os logs do AKS, do banco e do Key Vault precisam ir para o workspace do RG de seguranca."
  }

  assert {
    condition     = contains([for log in azurerm_monitor_diagnostic_setting.aks.enabled_log : log.category], "kube-audit-admin")
    error_message = "A auditoria do AKS precisa estar ligada."
  }

  assert {
    condition     = contains([for log in azurerm_monitor_diagnostic_setting.postgres.enabled_log : log.category], "PostgreSQLLogs")
    error_message = "Os logs do PostgreSQL precisam estar ligados."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.container_insights.destinations[0].log_analytics[0].workspace_resource_id == data.azurerm_log_analytics_workspace.seguranca.id
    error_message = "Os logs dos conteineres precisam ir para o workspace do RG de seguranca."
  }

  assert {
    condition     = data.azurerm_log_analytics_workspace.seguranca.resource_group_name == "rg-arquitetandoanuvem-seguranca-brs"
    error_message = "O workspace usado precisa ser o do RG de seguranca."
  }
}

run "sem_ip_liberado_so_o_cloud_shell_entra" {
  command = plan

  variables {
    ip_liberado = ""
  }

  assert {
    condition     = toset(azurerm_kubernetes_cluster.loja.api_server_access_profile[0].authorized_ip_ranges) == toset(["203.0.113.10/32"])
    error_message = "Sem ip_liberado, so o IP do Cloud Shell pode entrar."
  }
}

run "recusa_ip_liberado_invalido" {
  command = plan

  variables {
    ip_liberado = "nao-e-ip"
  }

  expect_failures = [var.ip_liberado]
}

run "recusa_liberar_a_internet_inteira" {
  command = plan

  variables {
    ip_liberado = "0.0.0.0"
  }

  expect_failures = [var.ip_liberado]
}

run "recusa_ip_do_cloud_shell_vazio" {
  command = plan

  variables {
    ip_cloud_shell = ""
  }

  expect_failures = [var.ip_cloud_shell]
}

run "recusa_spoke_sobreposto_ao_hub" {
  command = plan

  variables {
    faixa_spoke = "10.0.0.0/16"
  }

  expect_failures = [azurerm_virtual_network.spoke]
}
