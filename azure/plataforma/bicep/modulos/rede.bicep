@description('Prefixo dos nomes dos recursos.')
param prefixo string

@description('Região dos recursos de rede.')
param regiao string

@description('Abreviação da região usada no fim dos nomes.')
param regiaoAbreviada string

@description('Faixa de endereços da VNet do hub.')
param faixaHub string

@description('Faixa de endereços da VNet spoke.')
param faixaSpoke string

@description('Tags aplicadas aos recursos de rede.')
param tags object

var nomesNsg = [
  'compartilhada'
  'app'
  'dados'
]

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-01-01' = [for nome in nomesNsg: {
  name: 'nsg-${prefixo}-${nome}-${regiaoAbreviada}'
  location: regiao
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'nega-entrada-internet'
        properties: {
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'Internet'
          destinationAddressPrefix: '*'
        }
      }
    ]
  }
}]

resource hub 'Microsoft.Network/virtualNetworks@2024-01-01' = {
  name: 'vnet-${prefixo}-hub-${regiaoAbreviada}'
  location: regiao
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        faixaHub
      ]
    }
    subnets: [
      {
        name: 'AzureFirewallSubnet'
        properties: {
          addressPrefix: cidrSubnet(faixaHub, 26, 0)
        }
      }
      {
        name: 'GatewaySubnet'
        properties: {
          addressPrefix: cidrSubnet(faixaHub, 27, 2)
        }
      }
      {
        name: 'snet-compartilhada'
        properties: {
          addressPrefix: cidrSubnet(faixaHub, 24, 1)
          networkSecurityGroup: {
            id: nsg[0].id
          }
        }
      }
    ]
  }
}

resource spoke 'Microsoft.Network/virtualNetworks@2024-01-01' = {
  name: 'vnet-${prefixo}-spoke-${regiaoAbreviada}'
  location: regiao
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        faixaSpoke
      ]
    }
    subnets: [
      {
        name: 'snet-app'
        properties: {
          addressPrefix: cidrSubnet(faixaSpoke, 24, 1)
          networkSecurityGroup: {
            id: nsg[1].id
          }
        }
      }
      {
        name: 'snet-dados'
        properties: {
          addressPrefix: cidrSubnet(faixaSpoke, 24, 2)
          networkSecurityGroup: {
            id: nsg[2].id
          }
        }
      }
    ]
  }
}

resource hubParaSpoke 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-01-01' = {
  parent: hub
  name: 'peer-hub-para-spoke'
  properties: {
    remoteVirtualNetwork: {
      id: spoke.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
  }
}

resource spokeParaHub 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-01-01' = {
  parent: spoke
  name: 'peer-spoke-para-hub'
  dependsOn: [
    hubParaSpoke
  ]
  properties: {
    remoteVirtualNetwork: {
      id: hub.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
  }
}

output hub string = hub.name
output spoke string = spoke.name
