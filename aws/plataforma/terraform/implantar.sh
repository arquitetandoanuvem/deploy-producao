#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v terraform > /dev/null; then
  echo "Terraform nao encontrado. Rode antes: bash ../comum/instalar-terraform.sh"
  exit 1
fi

echo "==> Conta e regiao"
aws sts get-caller-identity --query "{conta:Account, usuario:Arn}" --output table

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
