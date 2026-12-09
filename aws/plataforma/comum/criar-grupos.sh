#!/usr/bin/env bash
set -euo pipefail

PREFIXO="${PREFIXO:-arquitetandoanuvem}"
conta=$(aws sts get-caller-identity --query Account --output text)
guarda_corpos=(
  "arn:aws:iam::${conta}:policy/${PREFIXO}-regioes-permitidas"
  "arn:aws:iam::${conta}:policy/${PREFIXO}-tags-obrigatorias"
)

remover=false
if [[ "${1:-}" == "--remover" ]]; then
  remover=true
fi

for equipe in plataforma seguranca redes; do
  grupo="grp-${PREFIXO}-${equipe}"
  existe=$(aws iam get-group --group-name "$grupo" --query Group.GroupName --output text 2> /dev/null || true)

  if $remover; then
    if [[ -n "$existe" ]]; then
      for arn in $(aws iam list-attached-group-policies --group-name "$grupo" --query "AttachedPolicies[].PolicyArn" --output text); do
        aws iam detach-group-policy --group-name "$grupo" --policy-arn "$arn"
      done
      for usuario in $(aws iam get-group --group-name "$grupo" --query "Users[].UserName" --output text); do
        aws iam remove-user-from-group --group-name "$grupo" --user-name "$usuario"
      done
      aws iam delete-group --group-name "$grupo"
      echo "removido    $grupo"
    else
      echo "inexistente $grupo"
    fi
    continue
  fi

  if [[ -n "$existe" ]]; then
    echo "ja existe   $grupo"
  else
    aws iam create-group --group-name "$grupo" --path "/${PREFIXO}/" > /dev/null
    echo "criado      $grupo"
  fi

  for arn in "${guarda_corpos[@]}"; do
    if aws iam get-policy --policy-arn "$arn" > /dev/null 2>&1; then
      aws iam attach-group-policy --group-name "$grupo" --policy-arn "$arn"
    else
      echo "            guarda-corpo ${arn##*/} ainda nao existe; implante a landing zone e rode o script de novo"
    fi
  done
done

if ! $remover; then
  echo
  aws iam list-groups --path-prefix "/${PREFIXO}/" --query "Groups[].{grupo:GroupName, criado:CreateDate}" --output table
fi
