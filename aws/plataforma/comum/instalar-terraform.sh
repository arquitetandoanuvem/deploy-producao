#!/usr/bin/env bash
set -euo pipefail

versao="${TERRAFORM_VERSAO:-$(curl -fsSL https://checkpoint-api.hashicorp.com/v1/check/terraform | jq -r .current_version)}"
destino="$HOME/bin"
mkdir -p "$destino"

echo "==> Instalando o Terraform $versao em $destino"
temporario=$(mktemp -d)
curl -fsSL -o "$temporario/terraform.zip" "https://releases.hashicorp.com/terraform/${versao}/terraform_${versao}_linux_amd64.zip"
unzip -o -q "$temporario/terraform.zip" -d "$destino"
rm -rf "$temporario"

if ! grep -q 'HOME/bin' "$HOME/.bashrc" 2> /dev/null; then
  echo 'export PATH="$HOME/bin:$PATH"' >> "$HOME/.bashrc"
fi
export PATH="$destino:$PATH"
terraform version
echo "Abra um novo terminal ou rode: export PATH=\"\$HOME/bin:\$PATH\""
