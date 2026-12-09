data "azurerm_subscription" "atual" {}

locals {
  areas = {
    gerenciamento = "Alertas, orcamentos e automacao da plataforma"
    seguranca     = "Arquivo de logs e auditoria"
    identidade    = "Ferramentas de gerenciamento de identidades"
    conectividade = "Rede hub, DNS e conectividade hibrida"
  }

  tags_padrao = {
    LandingZone   = "plataforma"
    CentroCusto   = var.centro_custo
    Ambiente      = var.ambiente
    GerenciadoPor = "terraform"
  }

  policy_regioes_permitidas    = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"
  policy_regioes_permitidas_rg = "/providers/Microsoft.Authorization/policyDefinitions/e765b5de-1225-4ba3-bd56-1ac6695af988"
  policy_tag_obrigatoria_rg    = "/providers/Microsoft.Authorization/policyDefinitions/96670d01-0a4d-4649-9c89-2d3abc0a5025"
}

resource "azurerm_resource_group" "area" {
  for_each = local.areas

  name     = "rg-${var.prefixo}-${each.key}-${var.regiao_abreviada}"
  location = var.regiao

  tags = merge(local.tags_padrao, {
    Area       = each.key
    Finalidade = each.value
  })

  lifecycle {
    precondition {
      condition     = contains(var.regioes_permitidas, var.regiao)
      error_message = "Os grupos de recursos somente podem ser criados em regioes permitidas."
    }

    precondition {
      condition     = alltrue([for tag in var.tags_obrigatorias : contains(keys(local.tags_padrao), tag)])
      error_message = "Toda tag obrigatoria precisa estar nas tags padrao, senao a policy negaria os proprios resource groups."
    }
  }
}

resource "azurerm_subscription_policy_assignment" "regioes_permitidas" {
  name                 = "${var.prefixo}-regioes-permitidas"
  display_name         = "${var.prefixo}: regiões permitidas para recursos"
  subscription_id      = data.azurerm_subscription.atual.id
  policy_definition_id = local.policy_regioes_permitidas

  parameters = jsonencode({
    listOfAllowedLocations = { value = var.regioes_permitidas }
  })
}

resource "azurerm_subscription_policy_assignment" "regioes_permitidas_rg" {
  name                 = "${var.prefixo}-regioes-permitidas-rg"
  display_name         = "${var.prefixo}: regiões permitidas para resource groups"
  subscription_id      = data.azurerm_subscription.atual.id
  policy_definition_id = local.policy_regioes_permitidas_rg

  parameters = jsonencode({
    listOfAllowedLocations = { value = var.regioes_permitidas }
  })
}

resource "azurerm_subscription_policy_assignment" "tag_obrigatoria" {
  for_each = toset(var.tags_obrigatorias)

  name                 = "${var.prefixo}-tag-${lower(each.key)}"
  display_name         = "${var.prefixo}: tag ${each.key} obrigatória nos resource groups"
  subscription_id      = data.azurerm_subscription.atual.id
  policy_definition_id = local.policy_tag_obrigatoria_rg

  parameters = jsonencode({
    tagName = { value = each.key }
  })
}
