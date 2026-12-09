@description('Prefixo dos nomes dos recursos.')
param prefixo string

@description('Região do workspace.')
param regiao string

@description('Abreviação da região usada no fim dos nomes.')
param regiaoAbreviada string

@description('Limite diário de ingestão, em GB.')
@minValue(1)
param cotaDiariaGb int

@description('Tags do workspace.')
param tags object

resource workspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'log-${prefixo}-seguranca-${regiaoAbreviada}'
  location: regiao
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
    workspaceCapping: {
      dailyQuotaGb: cotaDiariaGb
    }
  }
}

output id string = workspace.id
output nome string = workspace.name
