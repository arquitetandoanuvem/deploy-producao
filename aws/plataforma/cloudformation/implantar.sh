#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

REGIAO="sa-east-1"
STACK="arquitetandoanuvem-plataforma"

if ! command -v cfn-lint > /dev/null; then
  echo "==> Instalando o cfn-lint"
  pip3 install --user --quiet cfn-lint
  export PATH="$HOME/.local/bin:$PATH"
fi

echo "==> Conta e regiao"
aws sts get-caller-identity --query "{conta:Account, usuario:Arn}" --output table

echo "==> Rodando o linter"
cfn-lint plataforma.yaml

echo "==> Validando o template na AWS"
aws cloudformation validate-template --region "$REGIAO" --template-body file://plataforma.yaml > /dev/null

echo "==> Rodando os testes"
bash tests/testar.sh

echo "==> Gerando o change set (o que vai mudar)"
aws cloudformation deploy --region "$REGIAO" --stack-name "$STACK" \
  --template-file plataforma.yaml --capabilities CAPABILITY_NAMED_IAM --no-execute-changeset

read -r -p "Executar o change set acima? Digite 'sim' para confirmar: " resposta
if [[ "$resposta" != "sim" ]]; then
  echo "Nada foi aplicado. O change set fica pendente no console e pode ser apagado."
  exit 0
fi

echo "==> Aplicando"
aws cloudformation deploy --region "$REGIAO" --stack-name "$STACK" \
  --template-file plataforma.yaml --capabilities CAPABILITY_NAMED_IAM
aws cloudformation describe-stacks --region "$REGIAO" --stack-name "$STACK" --query "Stacks[0].Outputs" --output table
