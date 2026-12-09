#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.."

LOCAL="brazilsouth"
PREFIXO="arquitetandoanuvem"
falhas=0

ok() { echo "  ok    $1"; }
falha() { echo "  FALHA $1"; falhas=$((falhas + 1)); }

verificar() {
  local descricao="$1" filtro="$2"
  if jq -e "$filtro" "$plano" > /dev/null; then ok "$descricao"; else falha "$descricao"; fi
}

deve_falhar() {
  local descricao="$1" mensagem="$2"
  shift 2
  local saida
  if saida=$(az deployment sub validate --location "$LOCAL" --template-file main.bicep "$@" -o none 2>&1); then
    falha "$descricao (a validacao passou, mas deveria falhar)"
  elif [[ -n "$mensagem" ]] && ! grep -q "$mensagem" <<< "$saida"; then
    falha "$descricao (falhou por outro motivo: $(head -c 300 <<< "$saida"))"
  else
    ok "$descricao"
  fi
}

plano=$(mktemp)
trap 'rm -f "$plano"' EXIT

echo "==> Simulando a implantacao (what-if, nada e criado)"
if ! az deployment sub what-if --location "$LOCAL" --template-file main.bicep --parameters main.bicepparam \
  --result-format FullResourcePayloads --no-pretty-print -o json > "$plano"; then
  echo "O what-if falhou; os testes nao podem continuar."
  exit 1
fi

echo "==> O que precisa existir"

rgs='[.changes[] | (.after // .before) | select(.type == "Microsoft.Resources/resourceGroups")]'
policies='[.changes[] | (.after // .before) | select(.type == "Microsoft.Authorization/policyAssignments")]'

verificar "cria as quatro areas do CAF" \
  "$rgs | map(.name) | sort == ([\"gerenciamento\",\"seguranca\",\"identidade\",\"conectividade\"] | map(\"rg-$PREFIXO-\" + . + \"-brs\") | sort)"

verificar "todos os resource groups ficam em brazilsouth" \
  "$rgs | all(.location == \"brazilsouth\")"

verificar "todo resource group tem as tags obrigatorias preenchidas" \
  "$rgs | all(.tags as \$t | [\"LandingZone\",\"CentroCusto\",\"Ambiente\"] | all((\$t[.] // \"\") != \"\"))"

verificar "a tag LandingZone e plataforma" \
  "$rgs | all(.tags.LandingZone == \"plataforma\")"

verificar "a tag Area e o nome da area" \
  "$rgs | all(.name == (\"rg-$PREFIXO-\" + .tags.Area + \"-brs\"))"

verificar "a tag GerenciadoPor e bicep" \
  "$rgs | all(.tags.GerenciadoPor == \"bicep\")"

verificar "regioes permitidas usa a policy nativa Allowed locations e so aceita brazilsouth" \
  "$policies | map(select(.name == \"$PREFIXO-regioes-permitidas\")) | length == 1 and all(.properties.policyDefinitionId | endswith(\"/e56962a6-4747-49cd-b67b-bf8b01975c4c\")) and all(.properties.parameters.listOfAllowedLocations.value == [\"brazilsouth\"])"

verificar "regioes permitidas para resource groups usa a policy nativa e so aceita brazilsouth" \
  "$policies | map(select(.name == \"$PREFIXO-regioes-permitidas-rg\")) | length == 1 and all(.properties.policyDefinitionId | endswith(\"/e765b5de-1225-4ba3-bd56-1ac6695af988\")) and all(.properties.parameters.listOfAllowedLocations.value == [\"brazilsouth\"])"

verificar "ha uma policy de tag obrigatoria para LandingZone, CentroCusto e Ambiente" \
  "$policies | map(select(.properties.policyDefinitionId | endswith(\"/96670d01-0a4d-4649-9c89-2d3abc0a5025\")) | .properties.parameters.tagName.value) | sort == ([\"LandingZone\",\"CentroCusto\",\"Ambiente\"] | sort)"

vnets='[.changes[] | select(((.after // .before).type // "") == "Microsoft.Network/virtualNetworks")]'
rg_con="/resourceGroups/rg-$PREFIXO-conectividade-brs/"

verificar "hub e spoke ficam no RG de conectividade" \
  "$vnets | length == 2 and all(.resourceId | ascii_downcase | contains(\"$rg_con\" | ascii_downcase))"

verificar "hub usa 10.0.0.0/16 e spoke 10.1.0.0/16" \
  "$vnets | map(.after // .before) | (map({key: .name, value: .properties.addressSpace.addressPrefixes}) | from_entries) == {\"vnet-$PREFIXO-hub-brs\": [\"10.0.0.0/16\"], \"vnet-$PREFIXO-spoke-brs\": [\"10.1.0.0/16\"]}"

verificar "sub-redes do hub: firewall /26, gateway /27 e compartilhada /24" \
  "$vnets | map(.after // .before) | map(select(.name == \"vnet-$PREFIXO-hub-brs\")) | .[0].properties.subnets | (map({key: .name, value: .properties.addressPrefix}) | from_entries) == {\"AzureFirewallSubnet\": \"10.0.0.0/26\", \"GatewaySubnet\": \"10.0.0.64/27\", \"snet-compartilhada\": \"10.0.1.0/24\"}"

verificar "sub-redes do spoke: app e dados /24" \
  "$vnets | map(.after // .before) | map(select(.name == \"vnet-$PREFIXO-spoke-brs\")) | .[0].properties.subnets | (map({key: .name, value: .properties.addressPrefix}) | from_entries) == {\"snet-app\": \"10.1.1.0/24\", \"snet-dados\": \"10.1.2.0/24\"}"

verificar "so as sub-redes compartilhada, app e dados tem NSG" \
  "$vnets | map(.after // .before) | map(.properties.subnets[]) | map(select(.properties.networkSecurityGroup.id != null) | .name) | sort == [\"snet-app\", \"snet-compartilhada\", \"snet-dados\"]"

verificar "todo NSG nega a entrada vinda da internet" \
  "[.changes[] | (.after // .before) | select(.type == \"Microsoft.Network/networkSecurityGroups\")] | length == 3 and all(.properties.securityRules | any(.properties.direction == \"Inbound\" and .properties.access == \"Deny\" and .properties.sourceAddressPrefix == \"Internet\"))"

verificar "peering nos dois sentidos, com trafego encaminhado permitido" \
  "[.changes[] | (.after // .before) | select(.type == \"Microsoft.Network/virtualNetworks/virtualNetworkPeerings\")] | (map(.name | split(\"/\") | last) | sort == [\"peer-hub-para-spoke\", \"peer-spoke-para-hub\"]) and all(.properties.allowForwardedTraffic == true)"

verificar "workspace de logs no RG de seguranca, com 30 dias e limite de 1 GB por dia" \
  "[.changes[] | select(((.after // .before).type // \"\") == \"Microsoft.OperationalInsights/workspaces\")] | length == 1 and all(.resourceId | ascii_downcase | contains(\"/resourcegroups/rg-$PREFIXO-seguranca-brs/\")) and all((.after // .before) | .name == \"log-$PREFIXO-seguranca-brs\" and .properties.retentionInDays == 30 and .properties.workspaceCapping.dailyQuotaGb == 1)"

verificar "Activity Log da assinatura enviado ao workspace com Administrative, Security e Policy" \
  "[.changes[] | (.after // .before) | select(.type == \"Microsoft.Insights/diagnosticSettings\")] | length == 1 and all((.properties.workspaceId | ascii_downcase | endswith(\"/workspaces/log-$PREFIXO-seguranca-brs\")) and ([.properties.logs[] | select(.enabled) | .category] | sort == [\"Administrative\", \"Policy\", \"Security\"]))"

echo "==> O que precisa ser barrado (validacao na Azure, nada e criado)"

deve_falhar "bloqueia regiao fora da lista" "somente podem ser criados em regioes permitidas" \
  --parameters regiao=eastus
deve_falhar "bloqueia tag obrigatoria que os resource groups nao tem" "Toda tag obrigatoria precisa estar nas tags padrao" \
  --parameters 'tagsObrigatorias=["LandingZone","Projeto"]'
deve_falhar "bloqueia prefixo com maiusculas" "letras minusculas" \
  --parameters prefixo=Arquitetandoanuvem
deve_falhar "bloqueia prefixo longo demais" "" \
  --parameters prefixo=arquitetandoanuvemdemais
deve_falhar "bloqueia lista de regioes vazia" "" \
  --parameters 'regioesPermitidas=[]'
deve_falhar "bloqueia centro de custo vazio" "CentroCusto nao pode ficar vazia" \
  --parameters 'centroCusto= '
deve_falhar "bloqueia faixas sobrepostas" "nao podem se sobrepor" \
  --parameters faixaSpoke=10.0.0.0/16
deve_falhar "bloqueia faixa que nao e /16" "" \
  --parameters faixaHub=10.0.0.0/24
deve_falhar "bloqueia ambiente vazio" "Ambiente nao pode ficar vazia" \
  --parameters 'ambiente= '

echo
if (( falhas > 0 )); then
  echo "$falhas teste(s) falharam."
  exit 1
fi
echo "Todos os testes passaram."
