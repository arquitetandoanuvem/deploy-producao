targetScope = 'subscription'

@description('Prefixo dos nomes dos recursos.')
@minLength(2)
@maxLength(20)
param prefixo string = 'arquitetandoanuvem'

@description('Região onde os resource groups são criados.')
param regiao string = 'brazilsouth'

@description('Abreviação da região usada no fim dos nomes.')
@minLength(2)
@maxLength(5)
param regiaoAbreviada string = 'brs'

@description('Regiões aceitas pela policy de regiões permitidas.')
@minLength(1)
param regioesPermitidas array = [
  'brazilsouth'
]

@description('Valor da tag CentroCusto.')
@minLength(1)
param centroCusto string = 'ti-plataforma'

@description('Valor da tag Ambiente.')
@minLength(1)
param ambiente string = 'demo'

@description('Tags que todo resource group da assinatura precisa ter.')
@minLength(1)
param tagsObrigatorias array = [
  'LandingZone'
  'CentroCusto'
  'Ambiente'
]

@description('Faixa de endereços da VNet do hub.')
param faixaHub string = '10.0.0.0/16'

@description('Faixa de endereços da VNet spoke.')
param faixaSpoke string = '10.1.0.0/16'

@description('Limite diário de ingestão do workspace de logs, em GB.')
@minValue(1)
param cotaDiariaLogsGb int = 1

var areas = [
  {
    nome: 'gerenciamento'
    finalidade: 'Alertas, orcamentos e automacao da plataforma'
  }
  {
    nome: 'seguranca'
    finalidade: 'Arquivo de logs e auditoria'
  }
  {
    nome: 'identidade'
    finalidade: 'Ferramentas de gerenciamento de identidades'
  }
  {
    nome: 'conectividade'
    finalidade: 'Rede hub, DNS e conectividade hibrida'
  }
]

var tagsPadrao = {
  LandingZone: 'plataforma'
  CentroCusto: centroCusto
  Ambiente: ambiente
  GerenciadoPor: 'bicep'
}

var tagsFaltando = filter(tagsObrigatorias, tag => !contains(tagsPadrao, tag))

var erros = concat(
  contains(regioesPermitidas, regiao) ? [] : ['Os grupos de recursos somente podem ser criados em regioes permitidas.'],
  empty(tagsFaltando) ? [] : ['Toda tag obrigatoria precisa estar nas tags padrao, senao a policy negaria os proprios resource groups: ${join(tagsFaltando, ', ')}.'],
  toLower(prefixo) == prefixo ? [] : ['O prefixo precisa estar em letras minusculas.'],
  empty(trim(centroCusto)) ? ['A tag CentroCusto nao pode ficar vazia.'] : [],
  empty(trim(ambiente)) ? ['A tag Ambiente nao pode ficar vazia.'] : [],
  endsWith(faixaHub, '/16') && endsWith(faixaSpoke, '/16') ? [] : ['As faixas do hub e do spoke precisam ser blocos /16.'],
  cidrSubnet(faixaHub, 16, 0) != cidrSubnet(faixaSpoke, 16, 0) ? [] : ['As faixas do hub e do spoke nao podem se sobrepor.']
)

var policyRegioesPermitidas = tenantResourceId('Microsoft.Authorization/policyDefinitions', 'e56962a6-4747-49cd-b67b-bf8b01975c4c')
var policyRegioesPermitidasRg = tenantResourceId('Microsoft.Authorization/policyDefinitions', 'e765b5de-1225-4ba3-bd56-1ac6695af988')
var policyTagObrigatoriaRg = tenantResourceId('Microsoft.Authorization/policyDefinitions', '96670d01-0a4d-4649-9c89-2d3abc0a5025')

resource area 'Microsoft.Resources/resourceGroups@2024-03-01' = [for a in areas: {
  name: empty(erros) ? 'rg-${prefixo}-${a.nome}-${regiaoAbreviada}' : fail(join(erros, ' '))
  location: regiao
  tags: union(tagsPadrao, {
    Area: a.nome
    Finalidade: a.finalidade
  })
}]

module rede 'modulos/rede.bicep' = {
  name: 'rede-hub-spoke'
  scope: resourceGroup('rg-${prefixo}-conectividade-${regiaoAbreviada}')
  dependsOn: [
    area
  ]
  params: {
    prefixo: prefixo
    regiao: regiao
    regiaoAbreviada: regiaoAbreviada
    faixaHub: faixaHub
    faixaSpoke: faixaSpoke
    tags: union(tagsPadrao, {
      Area: 'conectividade'
    })
  }
}

module logs 'modulos/logs.bicep' = {
  name: 'arquivo-de-logs'
  scope: resourceGroup('rg-${prefixo}-seguranca-${regiaoAbreviada}')
  dependsOn: [
    area
  ]
  params: {
    prefixo: prefixo
    regiao: regiao
    regiaoAbreviada: regiaoAbreviada
    cotaDiariaGb: cotaDiariaLogsGb
    tags: union(tagsPadrao, {
      Area: 'seguranca'
    })
  }
}

resource activityLog 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: '${prefixo}-activity-log'
  dependsOn: [
    logs
  ]
  properties: {
    workspaceId: resourceId(subscription().subscriptionId, 'rg-${prefixo}-seguranca-${regiaoAbreviada}', 'Microsoft.OperationalInsights/workspaces', 'log-${prefixo}-seguranca-${regiaoAbreviada}')
    logs: [
      {
        category: 'Administrative'
        enabled: true
      }
      {
        category: 'Security'
        enabled: true
      }
      {
        category: 'Policy'
        enabled: true
      }
    ]
  }
}

resource regioesPermitidasAtribuicao 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: '${prefixo}-regioes-permitidas'
  properties: {
    displayName: '${prefixo}: regiões permitidas para recursos'
    policyDefinitionId: policyRegioesPermitidas
    parameters: {
      listOfAllowedLocations: {
        value: regioesPermitidas
      }
    }
  }
}

resource regioesPermitidasRgAtribuicao 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: '${prefixo}-regioes-permitidas-rg'
  properties: {
    displayName: '${prefixo}: regiões permitidas para resource groups'
    policyDefinitionId: policyRegioesPermitidasRg
    parameters: {
      listOfAllowedLocations: {
        value: regioesPermitidas
      }
    }
  }
}

resource tagObrigatoria 'Microsoft.Authorization/policyAssignments@2024-04-01' = [for tag in tagsObrigatorias: {
  name: '${prefixo}-tag-${toLower(tag)}'
  properties: {
    displayName: '${prefixo}: tag ${tag} obrigatória nos resource groups'
    policyDefinitionId: policyTagObrigatoriaRg
    parameters: {
      tagName: {
        value: tag
      }
    }
  }
}]

output resourceGroups array = [for (a, i) in areas: {
  area: a.nome
  nome: area[i].name
}]

output policies array = concat([
  regioesPermitidasAtribuicao.name
  regioesPermitidasRgAtribuicao.name
], [for (tag, i) in tagsObrigatorias: tagObrigatoria[i].name])

output workspaceLogs string = logs.outputs.nome

output rede object = {
  hub: rede.outputs.hub
  spoke: rede.outputs.spoke
}
