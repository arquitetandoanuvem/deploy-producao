#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

LOCAL="brazilsouth"
STACK="arquitetandoanuvem-plataforma"

echo "==> Compilando e rodando o linter"
az bicep build --file main.bicep --stdout > /dev/null

echo "==> Validando na Azure (nada e criado)"
az deployment sub validate --location "$LOCAL" --template-file main.bicep --parameters main.bicepparam -o none

echo "==> Rodando os testes"
bash tests/testar.sh

echo "==> Mostrando o que vai mudar"
az deployment sub what-if --location "$LOCAL" --template-file main.bicep --parameters main.bicepparam

read -r -p "Criar ou atualizar o stack $STACK? Digite 'sim' para confirmar: " resposta
if [[ "$resposta" != "sim" ]]; then
  echo "Nada foi aplicado."
  exit 0
fi

echo "==> Aplicando"
az stack sub create --name "$STACK" --location "$LOCAL" \
  --template-file main.bicep --parameters main.bicepparam \
  --action-on-unmanage deleteAll --deny-settings-mode none --yes
