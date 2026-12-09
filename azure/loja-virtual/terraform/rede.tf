resource "azurerm_virtual_network" "spoke" {
  name                = "vnet-${local.nome}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  address_space       = [var.faixa_spoke]
  tags                = local.tags

  lifecycle {
    precondition {
      condition = alltrue([
        for faixa in concat(var.faixas_ocupadas, tolist(data.azurerm_virtual_network.hub.address_space)) :
        cidrsubnet(faixa, 0, 0) != cidrsubnet(var.faixa_spoke, 0, 0)
      ])
      error_message = "A faixa do spoke loja-virtual nao pode repetir a do hub nem a do spoke da plataforma."
    }
  }
}

resource "azurerm_subnet" "aks" {
  name                 = "snet-aks"
  resource_group_name  = azurerm_resource_group.loja.name
  virtual_network_name = azurerm_virtual_network.spoke.name
  address_prefixes     = [local.faixa_aks]
}

resource "azurerm_subnet" "dados" {
  name                              = "snet-dados"
  resource_group_name               = azurerm_resource_group.loja.name
  virtual_network_name              = azurerm_virtual_network.spoke.name
  address_prefixes                  = [local.faixa_dados]
  private_endpoint_network_policies = "Enabled"
}

resource "azurerm_network_security_group" "aks" {
  name                = "nsg-${var.prefixo}-loja-virtual-aks-${var.regiao_abreviada}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  tags                = local.tags

  security_rule {
    name                       = "permite-http-ips-liberados"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = ["80", "443"]
    source_address_prefixes    = local.cidrs_liberados
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "permite-sondas-load-balancer"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "AzureLoadBalancer"
    destination_address_prefix = "*"
  }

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

resource "azurerm_network_security_group" "dados" {
  name                = "nsg-${var.prefixo}-loja-virtual-dados-${var.regiao_abreviada}"
  resource_group_name = azurerm_resource_group.loja.name
  location            = azurerm_resource_group.loja.location
  tags                = local.tags

  security_rule {
    name                       = "permite-key-vault-do-aks"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = local.faixa_aks
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "permite-postgres-do-aks"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "5432"
    source_address_prefix      = local.faixa_aks
    destination_address_prefix = "*"
  }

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

resource "azurerm_subnet_network_security_group_association" "aks" {
  subnet_id                 = azurerm_subnet.aks.id
  network_security_group_id = azurerm_network_security_group.aks.id
}

resource "azurerm_subnet_network_security_group_association" "dados" {
  subnet_id                 = azurerm_subnet.dados.id
  network_security_group_id = azurerm_network_security_group.dados.id
}

resource "azurerm_virtual_network_peering" "spoke_para_hub" {
  name                      = "peer-loja-virtual-para-hub"
  resource_group_name       = azurerm_resource_group.loja.name
  virtual_network_name      = azurerm_virtual_network.spoke.name
  remote_virtual_network_id = data.azurerm_virtual_network.hub.id
  allow_forwarded_traffic   = true
}

resource "azurerm_virtual_network_peering" "hub_para_spoke" {
  name                      = "peer-hub-para-loja-virtual"
  resource_group_name       = data.azurerm_virtual_network.hub.resource_group_name
  virtual_network_name      = data.azurerm_virtual_network.hub.name
  remote_virtual_network_id = azurerm_virtual_network.spoke.id
  allow_forwarded_traffic   = true
}
