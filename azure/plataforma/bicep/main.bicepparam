using 'main.bicep'

param prefixo = 'arquitetandoanuvem'
param regiao = 'brazilsouth'
param regiaoAbreviada = 'brs'
param regioesPermitidas = [
  'brazilsouth'
]
param centroCusto = 'ti-plataforma'
param ambiente = 'demo'
param tagsObrigatorias = [
  'LandingZone'
  'CentroCusto'
  'Ambiente'
]
param faixaHub = '10.0.0.0/16'
param faixaSpoke = '10.1.0.0/16'
param cotaDiariaLogsGb = 1
