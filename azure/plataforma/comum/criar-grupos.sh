#!/usr/bin/env bash
set -euo pipefail

PREFIXO="${PREFIXO:-arquitetandoanuvem}"

declare -A GRUPOS=(
  [plataforma]="Equipe de plataforma: opera os resource groups de gerenciamento, identidade e conectividade"
  [seguranca]="Equipe de seguranca: guarda o arquivo de logs e acompanha a conformidade"
  [redes]="Equipe de redes: administra o hub, os spokes, os NSGs e os peerings"
)

remover=false
if [[ "${1:-}" == "--remover" ]]; then
  remover=true
fi

for equipe in plataforma seguranca redes; do
  nome="grp-${PREFIXO}-${equipe}"
  id=$(az ad group list --display-name "$nome" --query "[0].id" -o tsv)

  if $remover; then
    if [[ -n "$id" ]]; then
      az ad group delete --group "$id"
      echo "removido   $nome"
    else
      echo "inexistente $nome"
    fi
    continue
  fi

  if [[ -n "$id" ]]; then
    echo "ja existe  $nome"
  else
    az ad group create --display-name "$nome" --mail-nickname "$nome" \
      --description "${GRUPOS[$equipe]}" -o none
    echo "criado     $nome"
  fi
done

if ! $remover; then
  echo
  az ad group list --query "[?starts_with(displayName, 'grp-${PREFIXO}-')].{grupo:displayName, descricao:description}" -o table
fi
