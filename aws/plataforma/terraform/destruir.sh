#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

REGIAO="sa-east-1"

if aws eks describe-cluster --region "$REGIAO" --name eks-arquitetandoanuvem-loja > /dev/null 2>&1; then
  echo "A loja virtual ainda existe e usa a VPC hub. Rode antes: bash ../../loja-virtual/destruir.sh"
  exit 1
fi

echo "==> Conta e regiao"
aws sts get-caller-identity --query "{conta:Account, usuario:Arn}" --output table

read -r -p "Remover a landing zone de plataforma (Terraform) e os grupos das equipes? Digite 'sim' para confirmar: " resposta
if [[ "$resposta" != "sim" ]]; then
  echo "Nada foi removido."
  exit 0
fi

echo "==> Removendo os grupos das equipes (as policies anexadas impedem o destroy)"
bash ../comum/criar-grupos.sh --remover

echo "==> Inicializando"
terraform init -input=false

echo "==> Removendo"
terraform destroy -input=false -auto-approve
echo "Landing zone de plataforma removida."
