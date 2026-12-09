#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

REGIAO="sa-east-1"
STACK="arquitetandoanuvem-plataforma"

if aws eks describe-cluster --region "$REGIAO" --name eks-arquitetandoanuvem-loja > /dev/null 2>&1; then
  echo "A loja virtual ainda existe e usa a VPC hub. Rode antes: bash ../../loja-virtual/destruir.sh"
  exit 1
fi

echo "==> Conta e regiao"
aws sts get-caller-identity --query "{conta:Account, usuario:Arn}" --output table

read -r -p "Remover o stack $STACK e os grupos das equipes? Digite 'sim' para confirmar: " resposta
if [[ "$resposta" != "sim" ]]; then
  echo "Nada foi removido."
  exit 0
fi

echo "==> Removendo os grupos das equipes (as policies anexadas impedem a remocao do stack)"
bash ../comum/criar-grupos.sh --remover

echo "==> Removendo o stack"
aws cloudformation delete-stack --region "$REGIAO" --stack-name "$STACK"
aws cloudformation wait stack-delete-complete --region "$REGIAO" --stack-name "$STACK"
echo "Landing zone de plataforma removida."
