#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/terraform"

if [[ -z "${ARM_SUBSCRIPTION_ID:-}" ]]; then
  ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
  export ARM_SUBSCRIPTION_ID
fi

IP_CLOUD_SHELL="$(curl -4 -s --max-time 10 ifconfig.me)"
VARIAVEIS=(-var "ip_cloud_shell=${IP_CLOUD_SHELL}")
if [[ -n "${IP_LIBERADO:-}" ]]; then
  VARIAVEIS+=(-var "ip_liberado=${IP_LIBERADO}")
fi

read -r -p "Remover a loja virtual inteira (a plataforma continua)? Digite 'sim' para confirmar: " resposta
if [[ "$resposta" != "sim" ]]; then
  echo "Nada foi removido."
  exit 0
fi

terraform init -input=false
terraform destroy -input=false -auto-approve "${VARIAVEIS[@]}"
