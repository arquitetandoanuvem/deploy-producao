#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

if [[ -z "${ARM_SUBSCRIPTION_ID:-}" ]]; then
  ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
  export ARM_SUBSCRIPTION_ID
fi

if [[ "$(az group exists -n rg-arquitetandoanuvem-loja-virtual-brs)" == "true" ]]; then
  echo "A loja virtual ainda existe e usa o hub e o workspace de logs. Rode antes: bash ../../loja-virtual/destruir.sh"
  exit 1
fi

read -r -p "Remover a landing zone de plataforma (Terraform)? Digite 'sim' para confirmar: " resposta
if [[ "$resposta" != "sim" ]]; then
  echo "Nada foi removido."
  exit 0
fi

echo "==> Inicializando"
terraform init -input=false

echo "==> Removendo"
terraform destroy -input=false -auto-approve
echo "Landing zone de plataforma removida. Os grupos do Entra ID continuam; para remove-los: bash ../comum/criar-grupos.sh --remover"
