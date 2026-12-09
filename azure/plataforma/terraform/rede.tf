locals {
  rg_conectividade = azurerm_resource_group.area["conectividade"]

  tags_rede = merge(local.tags_padrao, {
    Area = "conectividade"
  })

  sub_redes_hub = {
    AzureFirewallSubnet = cidrsubnet(var.faixa_hub, 10, 0)
    GatewaySubnet       = cidrsubnet(var.faixa_hub, 11, 2)
    snet-compartilhada  = cidrsubnet(var.faixa_hub, 8, 1)
  }

  sub_redes_spoke = {
    snet-app   = cidrsubnet(var.faixa_spoke, 8, 1)
    snet-dados = cidrsubnet(var.faixa_spoke, 8, 2)
  }

  sub_redes_com_nsg = {
    compartilhada = azurerm_subnet.hub["snet-compartilhada"].id
    app           = azurerm_subnet.spoke["snet-app"].id
    dados         = azurerm_subnet.spoke["snet-dados"].id
  }
}

resource "azurerm_virtual_network" "hub" {
  name                = "vnet-${var.prefixo}-hub-${var.regiao_abreviada}"
  resource_group_name = local.rg_conectividade.name
  location            = local.rg_conectividade.location
  address_space       = [var.faixa_hub]
  tags                = local.tags_rede

  lifecycle {
    precondition {
      condition     = cidrsubnet(var.faixa_hub, 0, 0) != cidrsubnet(var.faixa_spoke, 0, 0)
      error_message = "As faixas do hub e do spoke nao podem se sobrepor."
    }
  }
}

resource "azurerm_virtual_network" "spoke" {
  name                = "vnet-${var.prefixo}-spoke-${var.regiao_abreviada}"
  resource_group_name = local.rg_conectividade.name
  location            = local.rg_conectividade.location
  address_space       = [var.faixa_spoke]
  tags                = local.tags_rede
}

resource "azurerm_subnet" "hub" {
  for_each = local.sub_redes_hub

  name                 = each.key
  resource_group_name  = local.rg_conectividade.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [each.value]
}

resource "azurerm_subnet" "spoke" {
  for_each = local.sub_redes_spoke

  name                 = each.key
  resource_group_name  = local.rg_conectividade.name
  virtual_network_name = azurerm_virtual_network.spoke.name
  address_prefixes     = [each.value]
}

resource "azurerm_network_security_group" "sub_rede" {
  for_each = toset(["compartilhada", "app", "dados"])

  name                = "nsg-${var.prefixo}-${each.key}-${var.regiao_abreviada}"
  resource_group_name = local.rg_conectividade.name
  location            = local.rg_conectividade.location
  tags                = local.tags_rede

  security_rule {
    name                       = "nega-entrada-internet"
    priority                   = 4000
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "sub_rede" {
  for_each = local.sub_redes_com_nsg

  subnet_id                 = each.value
  network_security_group_id = azurerm_network_security_group.sub_rede[each.key].id
}

resource "azurerm_virtual_network_peering" "hub_para_spoke" {
  name                      = "peer-hub-para-spoke"
  resource_group_name       = local.rg_conectividade.name
  virtual_network_name      = azurerm_virtual_network.hub.name
  remote_virtual_network_id = azurerm_virtual_network.spoke.id
  allow_forwarded_traffic   = true
}

resource "azurerm_virtual_network_peering" "spoke_para_hub" {
  name                      = "peer-spoke-para-hub"
  resource_group_name       = local.rg_conectividade.name
  virtual_network_name      = azurerm_virtual_network.spoke.name
  remote_virtual_network_id = azurerm_virtual_network.hub.id
  allow_forwarded_traffic   = true
}
