mock_provider "azurerm" {
  mock_data "azurerm_subscription" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000"
    }
  }
}

run "cria_as_quatro_areas_do_caf" {
  command = plan

  assert {
    condition     = toset(keys(azurerm_resource_group.area)) == toset(["gerenciamento", "seguranca", "identidade", "conectividade"])
    error_message = "A landing zone de plataforma precisa ter exatamente as areas gerenciamento, seguranca, identidade e conectividade."
  }

  assert {
    condition = alltrue([
      for area, rg in azurerm_resource_group.area : rg.name == "rg-arquitetandoanuvem-${area}-brs"
    ])
    error_message = "Os resource groups precisam seguir o padrao rg-<prefixo>-<area>-<regiao>."
  }

  assert {
    condition     = alltrue([for rg in azurerm_resource_group.area : rg.location == "brazilsouth"])
    error_message = "Todos os resource groups precisam ficar em brazilsouth."
  }
}

run "resource_groups_tem_as_tags_obrigatorias" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for rg in azurerm_resource_group.area : [
        for tag in var.tags_obrigatorias : lookup(rg.tags, tag, "") != ""
      ]
    ]))
    error_message = "Todo resource group precisa ter as tags obrigatorias preenchidas."
  }

  assert {
    condition     = alltrue([for rg in azurerm_resource_group.area : rg.tags["LandingZone"] == "plataforma"])
    error_message = "A tag LandingZone dos resource groups de plataforma precisa ser plataforma."
  }

  assert {
    condition     = alltrue([for area, rg in azurerm_resource_group.area : rg.tags["Area"] == area])
    error_message = "A tag Area precisa ser o nome da area do resource group."
  }

  assert {
    condition     = alltrue([for rg in azurerm_resource_group.area : rg.tags["GerenciadoPor"] == "terraform"])
    error_message = "A tag GerenciadoPor precisa ser terraform."
  }
}

run "policies_restringem_regiao_e_exigem_tags" {
  command = plan

  assert {
    condition     = endswith(azurerm_subscription_policy_assignment.regioes_permitidas.policy_definition_id, "/e56962a6-4747-49cd-b67b-bf8b01975c4c")
    error_message = "A atribuicao de regioes permitidas precisa usar a policy nativa Allowed locations."
  }

  assert {
    condition     = endswith(azurerm_subscription_policy_assignment.regioes_permitidas_rg.policy_definition_id, "/e765b5de-1225-4ba3-bd56-1ac6695af988")
    error_message = "A atribuicao de regioes permitidas para resource groups precisa usar a policy nativa Allowed locations for resource groups."
  }

  assert {
    condition     = jsondecode(azurerm_subscription_policy_assignment.regioes_permitidas.parameters).listOfAllowedLocations.value == ["brazilsouth"]
    error_message = "A policy de regioes permitidas precisa aceitar so brazilsouth."
  }

  assert {
    condition     = jsondecode(azurerm_subscription_policy_assignment.regioes_permitidas_rg.parameters).listOfAllowedLocations.value == ["brazilsouth"]
    error_message = "A policy de regioes permitidas para resource groups precisa aceitar so brazilsouth."
  }

  assert {
    condition     = toset(keys(azurerm_subscription_policy_assignment.tag_obrigatoria)) == toset(["LandingZone", "CentroCusto", "Ambiente"])
    error_message = "Precisa haver uma policy de tag obrigatoria para LandingZone, CentroCusto e Ambiente."
  }

  assert {
    condition = alltrue([
      for tag, p in azurerm_subscription_policy_assignment.tag_obrigatoria :
      endswith(p.policy_definition_id, "/96670d01-0a4d-4649-9c89-2d3abc0a5025") && jsondecode(p.parameters).tagName.value == tag
    ])
    error_message = "Cada policy de tag precisa usar a policy nativa Require a tag on resource groups com a tag certa."
  }

  assert {
    condition = alltrue([
      azurerm_subscription_policy_assignment.regioes_permitidas.subscription_id == "/subscriptions/00000000-0000-0000-0000-000000000000",
      azurerm_subscription_policy_assignment.regioes_permitidas_rg.subscription_id == "/subscriptions/00000000-0000-0000-0000-000000000000",
    ])
    error_message = "As policies precisam ser atribuidas na assinatura atual."
  }
}

run "bloqueia_regiao_fora_da_lista" {
  command = plan

  variables {
    regiao = "eastus"
  }

  expect_failures = [azurerm_resource_group.area]
}

run "bloqueia_tag_obrigatoria_que_os_resource_groups_nao_tem" {
  command = plan

  variables {
    tags_obrigatorias = ["LandingZone", "Projeto"]
  }

  expect_failures = [azurerm_resource_group.area]
}

run "bloqueia_prefixo_fora_do_padrao" {
  command = plan

  variables {
    prefixo = "Arquitetandoanuvem"
  }

  expect_failures = [var.prefixo]
}

run "bloqueia_lista_de_regioes_vazia" {
  command = plan

  variables {
    regioes_permitidas = []
  }

  expect_failures = [var.regioes_permitidas]
}

run "bloqueia_centro_de_custo_vazio" {
  command = plan

  variables {
    centro_custo = " "
  }

  expect_failures = [var.centro_custo]
}

run "bloqueia_ambiente_vazio" {
  command = plan

  variables {
    ambiente = ""
  }

  expect_failures = [var.ambiente]
}

run "rede_hub_spoke_no_rg_de_conectividade" {
  command = plan

  assert {
    condition = alltrue([
      azurerm_virtual_network.hub.resource_group_name == "rg-arquitetandoanuvem-conectividade-brs",
      azurerm_virtual_network.spoke.resource_group_name == "rg-arquitetandoanuvem-conectividade-brs",
    ])
    error_message = "As VNets do hub e do spoke precisam ficar no RG de conectividade."
  }

  assert {
    condition = alltrue([
      azurerm_virtual_network.hub.name == "vnet-arquitetandoanuvem-hub-brs",
      azurerm_virtual_network.spoke.name == "vnet-arquitetandoanuvem-spoke-brs",
    ])
    error_message = "As VNets precisam seguir o padrao vnet-<prefixo>-<papel>-<regiao>."
  }

  assert {
    condition = alltrue([
      tolist(azurerm_virtual_network.hub.address_space) == tolist(["10.0.0.0/16"]),
      tolist(azurerm_virtual_network.spoke.address_space) == tolist(["10.1.0.0/16"]),
    ])
    error_message = "O hub precisa usar 10.0.0.0/16 e o spoke 10.1.0.0/16."
  }

  assert {
    condition = tomap({ for nome, s in azurerm_subnet.hub : nome => one(s.address_prefixes) }) == tomap({
      AzureFirewallSubnet = "10.0.0.0/26"
      GatewaySubnet       = "10.0.0.64/27"
      snet-compartilhada  = "10.0.1.0/24"
    })
    error_message = "O hub precisa ter AzureFirewallSubnet 10.0.0.0/26, GatewaySubnet 10.0.0.64/27 e snet-compartilhada 10.0.1.0/24."
  }

  assert {
    condition = tomap({ for nome, s in azurerm_subnet.spoke : nome => one(s.address_prefixes) }) == tomap({
      snet-app   = "10.1.1.0/24"
      snet-dados = "10.1.2.0/24"
    })
    error_message = "O spoke precisa ter snet-app 10.1.1.0/24 e snet-dados 10.1.2.0/24."
  }

  assert {
    condition     = toset(keys(azurerm_subnet_network_security_group_association.sub_rede)) == toset(["compartilhada", "app", "dados"])
    error_message = "As sub-redes compartilhada, app e dados precisam ter NSG; as sub-redes de firewall e gateway nao podem ter."
  }

  assert {
    condition = alltrue([
      for nsg in azurerm_network_security_group.sub_rede : anytrue([
        for r in nsg.security_rule : r.direction == "Inbound" && r.access == "Deny" && r.source_address_prefix == "Internet"
      ])
    ])
    error_message = "Todo NSG precisa negar a entrada vinda da internet."
  }

  assert {
    condition = alltrue([
      azurerm_virtual_network_peering.hub_para_spoke.virtual_network_name == azurerm_virtual_network.hub.name,
      azurerm_virtual_network_peering.spoke_para_hub.virtual_network_name == azurerm_virtual_network.spoke.name,
      azurerm_virtual_network_peering.hub_para_spoke.allow_forwarded_traffic,
      azurerm_virtual_network_peering.spoke_para_hub.allow_forwarded_traffic,
    ])
    error_message = "O peering precisa existir nos dois sentidos, com trafego encaminhado permitido."
  }
}

run "bloqueia_faixas_sobrepostas" {
  command = plan

  variables {
    faixa_spoke = "10.0.0.0/16"
  }

  expect_failures = [azurerm_virtual_network.hub]
}

run "bloqueia_faixa_que_nao_e_16" {
  command = plan

  variables {
    faixa_hub = "10.0.0.0/24"
  }

  expect_failures = [var.faixa_hub]
}

run "arquivo_de_logs_no_rg_de_seguranca" {
  command = plan

  assert {
    condition     = azurerm_log_analytics_workspace.seguranca.name == "log-arquitetandoanuvem-seguranca-brs"
    error_message = "O workspace de logs precisa se chamar log-arquitetandoanuvem-seguranca-brs."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.seguranca.resource_group_name == "rg-arquitetandoanuvem-seguranca-brs"
    error_message = "O workspace de logs precisa ficar no RG de seguranca."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.seguranca.retention_in_days == 30 && azurerm_log_analytics_workspace.seguranca.daily_quota_gb == 1
    error_message = "O workspace precisa reter 30 dias e ter limite diario de 1 GB."
  }

  assert {
    condition     = azurerm_monitor_diagnostic_setting.activity_log.target_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000"
    error_message = "O Activity Log da assinatura precisa ser enviado ao workspace."
  }

  assert {
    condition     = toset([for log in azurerm_monitor_diagnostic_setting.activity_log.enabled_log : log.category]) == toset(["Administrative", "Security", "Policy"])
    error_message = "O Activity Log precisa enviar as categorias Administrative, Security e Policy."
  }
}

run "bloqueia_cota_de_logs_zerada" {
  command = plan

  variables {
    cota_diaria_logs_gb = 0
  }

  expect_failures = [var.cota_diaria_logs_gb]
}
