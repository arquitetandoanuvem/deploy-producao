data "azurerm_client_config" "atual" {}

data "azurerm_virtual_network" "hub" {
  name                = "vnet-${var.prefixo}-hub-${var.regiao_abreviada}"
  resource_group_name = "rg-${var.prefixo}-conectividade-${var.regiao_abreviada}"
}

data "azurerm_log_analytics_workspace" "seguranca" {
  name                = "log-${var.prefixo}-seguranca-${var.regiao_abreviada}"
  resource_group_name = "rg-${var.prefixo}-seguranca-${var.regiao_abreviada}"
}

locals {
  nome = "${var.prefixo}-loja-virtual-${var.regiao_abreviada}"

  ips_liberados   = distinct(compact([var.ip_cloud_shell, var.ip_liberado]))
  cidrs_liberados = [for ip in local.ips_liberados : "${ip}/32"]

  rotulo_dns = "loja-arqnuvem-${random_string.sufixo.result}"
  fqdn_loja  = "${local.rotulo_dns}.${var.regiao}.cloudapp.azure.com"

  faixa_aks   = cidrsubnet(var.faixa_spoke, 6, 0)
  faixa_dados = cidrsubnet(var.faixa_spoke, 8, 4)

  tags = {
    LandingZone   = "loja-virtual"
    CentroCusto   = var.centro_custo
    Ambiente      = var.ambiente
    GerenciadoPor = "terraform"
  }
}

resource "random_string" "sufixo" {
  length  = 5
  upper   = false
  special = false
}

resource "azurerm_resource_group" "loja" {
  name     = "rg-${local.nome}"
  location = var.regiao
  tags     = local.tags
}
