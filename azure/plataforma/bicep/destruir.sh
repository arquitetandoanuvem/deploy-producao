#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

STACK="arquitetandoanuvem-plataforma"

if [[ "$(az group exists -n rg-arquitetandoanuvem-loja-virtual-brs)" == "true" ]]; then
  echo "A loja virtual ainda existe e usa o hub e o workspace de logs. Rode antes: bash ../../loja-virtual/destruir.sh"
  exit 1
fi

read -r -p "Remover o stack $STACK e tudo o que ele criou? Digite 'sim' para confirmar: " resposta
if [[ "$resposta" != "sim" ]]; then
  echo "Nada foi removido."
  exit 0
fi

echo "==> Removendo"
az stack sub delete --name "$STACK" --action-on-unmanage deleteAll --yes
echo "Landing zone de plataforma removida. Os grupos do Entra ID continuam; para remove-los: bash ../comum/criar-grupos.sh --remover"
