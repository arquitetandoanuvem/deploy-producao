#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

if [[ -z "${ARM_SUBSCRIPTION_ID:-}" ]]; then
  ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
  export ARM_SUBSCRIPTION_ID
fi

echo "==> Inicializando"
terraform init -input=false

echo "==> Conferindo formato"
terraform fmt -check -recursive

echo "==> Validando a configuracao"
terraform validate

echo "==> Rodando os testes"
terraform test

echo "==> Gerando o plano"
terraform plan -input=false -out plataforma.tfplan

read -r -p "Aplicar o plano acima? Digite 'sim' para confirmar: " resposta
if [[ "$resposta" != "sim" ]]; then
  echo "Nada foi aplicado."
  exit 0
fi

echo "==> Aplicando"
terraform apply -input=false plataforma.tfplan
