#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.."

REGIAO="sa-east-1"
PREFIXO="arquitetandoanuvem"
STACK="arquitetandoanuvem-plataforma-teste"
falhas=0

ok() { echo "  ok    $1"; }
falha() { echo "  FALHA $1"; falhas=$((falhas + 1)); }

verificar() {
  local descricao="$1" filtro="$2"
  if jq -e "$filtro" "$plano" > /dev/null; then ok "$descricao"; else falha "$descricao"; fi
}

limpar() {
  local estado
  estado=$(aws cloudformation describe-stacks --region "$REGIAO" --stack-name "$STACK" \
    --query "Stacks[0].StackStatus" --output text 2> /dev/null || true)
  if [[ "$estado" == "REVIEW_IN_PROGRESS" ]]; then
    aws cloudformation delete-stack --region "$REGIAO" --stack-name "$STACK"
    aws cloudformation wait stack-delete-complete --region "$REGIAO" --stack-name "$STACK"
  fi
}

criar_change_set() {
  local nome="$1"
  shift
  aws cloudformation create-change-set --region "$REGIAO" --stack-name "$STACK" \
    --change-set-name "$nome" --change-set-type CREATE \
    --template-body file://plataforma.yaml --capabilities CAPABILITY_NAMED_IAM "$@" \
    --query Id --output text
}

deve_falhar() {
  local descricao="$1" mensagem="$2"
  shift 2
  local saida
  if saida=$(criar_change_set "falha-$(date +%s)" --parameters "$@" 2>&1); then
    falha "$descricao (o change set foi aceito, mas deveria ser recusado)"
    limpar
  elif [[ -n "$mensagem" ]] && ! grep -q "$mensagem" <<< "$saida"; then
    falha "$descricao (falhou por outro motivo: $(head -c 300 <<< "$saida"))"
  else
    ok "$descricao"
  fi
}

plano=$(mktemp)
trap 'rm -f "$plano"; limpar' EXIT

limpar

echo "==> Gerando um change set de teste (nada e criado)"
if ! id=$(criar_change_set "teste-$(date +%s)"); then
  echo "Nao foi possivel criar o change set; os testes nao podem continuar."
  exit 1
fi
if ! aws cloudformation wait change-set-create-complete --region "$REGIAO" --change-set-name "$id"; then
  aws cloudformation describe-change-set --region "$REGIAO" --change-set-name "$id" --query StatusReason --output text
  exit 1
fi
aws cloudformation describe-change-set --region "$REGIAO" --change-set-name "$id" --include-property-values \
  --query "Changes[].ResourceChange.{id:LogicalResourceId, tipo:ResourceType, depois:AfterContext}" --output json \
  | jq '[.[] | .props = ((.depois // "{}") | fromjson | .Properties // {})]' > "$plano"

echo "==> O que precisa existir"

grupos='[.[] | select(.tipo == "AWS::ResourceGroups::Group") | .props]'
tags_de='(.Tags | map({key: .Key, value: .Value}) | from_entries)'

verificar "cria as quatro areas como resource groups" \
  "$grupos | map(.Name) | sort == ([\"gerenciamento\",\"seguranca\",\"identidade\",\"conectividade\"] | map(\"rg-$PREFIXO-\" + . + \"-sae1\") | sort)"

verificar "cada resource group reune os recursos pela tag Area" \
  "$grupos | all(. as \$g | \$g.ResourceQuery.Query.TagFilters | any(.Key == \"Area\" and .Values == [(\$g.Name | split(\"-\") | .[2])]))"

verificar "todo resource group tem as tags obrigatorias preenchidas" \
  "$grupos | all($tags_de as \$t | [\"LandingZone\",\"CentroCusto\",\"Ambiente\"] | all((\$t[.] // \"\") != \"\"))"

verificar "as tags LandingZone e GerenciadoPor sao plataforma e cloudformation" \
  "$grupos | all($tags_de | .LandingZone == \"plataforma\" and .GerenciadoPor == \"cloudformation\")"

verificar "o guarda-corpo de regioes nega tudo fora de sa-east-1 e libera o IAM" \
  "[.[] | select(.id == \"GuardaCorpoRegioes\") | .props.PolicyDocument.Statement[]] | all(.Effect == \"Deny\" and .Condition.StringNotEquals[\"aws:RequestedRegion\"] == [\"sa-east-1\"] and (.NotAction | index(\"iam:*\") != null))"

verificar "o guarda-corpo de tags nega a criacao sem LandingZone, CentroCusto ou Ambiente" \
  "[.[] | select(.id == \"GuardaCorpoTags\") | .props.PolicyDocument.Statement[]] | length == 12 and all(.Effect == \"Deny\") and (map(.Condition.Null | keys[0] | ltrimstr(\"aws:RequestTag/\")) | unique | sort == [\"Ambiente\",\"CentroCusto\",\"LandingZone\"])"

verificar "hub usa 10.10.0.0/16 e spoke 10.11.0.0/16" \
  "(map(select(.tipo == \"AWS::EC2::VPC\")) | map({key: .id, value: .props.CidrBlock}) | from_entries) == {\"VpcHub\": \"10.10.0.0/16\", \"VpcSpoke\": \"10.11.0.0/16\"}"

verificar "sub-redes com as faixas esperadas, na zona sa-east-1a" \
  "(map(select(.tipo == \"AWS::EC2::Subnet\")) | map({key: .id, value: .props.CidrBlock}) | from_entries) == {\"SubRedeHubFirewall\": \"10.10.0.0/26\", \"SubRedeHubTransit\": \"10.10.0.64/27\", \"SubRedeHubCompartilhada\": \"10.10.1.0/24\", \"SubRedeSpokeApp\": \"10.11.1.0/24\", \"SubRedeSpokeDados\": \"10.11.2.0/24\"} and (map(select(.tipo == \"AWS::EC2::Subnet\")) | all(.props.AvailabilityZone == \"sa-east-1a\"))"

verificar "security groups so aceitam entrada das faixas do hub e do spoke" \
  "map(select(.tipo == \"AWS::EC2::SecurityGroup\")) | length == 3 and all(.props.SecurityGroupIngress | map(.CidrIp) | sort == [\"10.10.0.0/16\", \"10.11.0.0/16\"])"

verificar "peering entre hub e spoke, com rotas nos dois sentidos" \
  "(map(select(.tipo == \"AWS::EC2::VPCPeeringConnection\")) | length == 1) and (map(select(.tipo == \"AWS::EC2::Route\") | .props.DestinationCidrBlock) | sort == [\"10.10.0.0/16\", \"10.11.0.0/16\"])"

verificar "toda sub-rede esta associada a uma tabela de rotas" \
  "map(select(.tipo == \"AWS::EC2::SubnetRouteTableAssociation\")) | length == 5"

aws cloudformation delete-change-set --region "$REGIAO" --change-set-name "$id"
limpar

echo "==> O que precisa ser barrado (change set recusado, nada e criado)"

deve_falhar "bloqueia regiao fora da lista" "somente podem ser criados em regioes permitidas" \
  ParameterKey=RegioesPermitidas,ParameterValue=us-east-1
deve_falhar "bloqueia zona de outra regiao" "" \
  ParameterKey=Zona,ParameterValue=us-east-1a
deve_falhar "bloqueia prefixo fora do padrao" "letras minusculas" \
  ParameterKey=Prefixo,ParameterValue=Arquitetandoanuvem
deve_falhar "bloqueia centro de custo vazio" "CentroCusto nao pode ficar vazia" \
  "ParameterKey=CentroCusto,ParameterValue= "
deve_falhar "bloqueia ambiente vazio" "Ambiente nao pode ficar vazia" \
  "ParameterKey=Ambiente,ParameterValue= "
deve_falhar "bloqueia faixas sobrepostas" "nao podem se sobrepor" \
  ParameterKey=FaixaSpoke,ParameterValue=10.10.0.0/16
deve_falhar "bloqueia faixa que nao e /16" "bloco /16" \
  ParameterKey=FaixaHub,ParameterValue=10.10.0.0/24

echo
if (( falhas > 0 )); then
  echo "$falhas teste(s) falharam."
  exit 1
fi
echo "Todos os testes passaram."
