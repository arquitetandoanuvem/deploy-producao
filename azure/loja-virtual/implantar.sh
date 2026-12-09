#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
RAIZ="$(pwd)"
PREFIXO="arquitetandoanuvem"
RG_SEGURANCA="rg-${PREFIXO}-seguranca-brs"
WORKSPACE="log-${PREFIXO}-seguranca-brs"

etapa() { echo; echo "==> $1"; }

etapa "Conferindo a assinatura e o IP do Cloud Shell"
if [[ -z "${ARM_SUBSCRIPTION_ID:-}" ]]; then
  ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
  export ARM_SUBSCRIPTION_ID
fi
az account show --query "{assinatura:name, usuario:user.name}" -o table

IP_CLOUD_SHELL="$(curl -4 -s --max-time 10 ifconfig.me)"
if [[ ! "$IP_CLOUD_SHELL" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Nao foi possivel descobrir o IP do Cloud Shell (resposta: '$IP_CLOUD_SHELL')."
  exit 1
fi
echo "IP do Cloud Shell: $IP_CLOUD_SHELL"

VARIAVEIS=(-var "ip_cloud_shell=${IP_CLOUD_SHELL}")
if [[ -n "${IP_LIBERADO:-}" ]]; then
  VARIAVEIS+=(-var "ip_liberado=${IP_LIBERADO}")
fi

if ! az monitor log-analytics workspace show -g "$RG_SEGURANCA" -n "$WORKSPACE" -o none 2>/dev/null; then
  echo "O workspace $WORKSPACE nao existe. Aplique antes a landing zone de plataforma (azure/plataforma/terraform)."
  exit 1
fi

etapa "Testando a aplicacao (pytest)"
python3 -m venv "$HOME/.venv-loja-virtual"
"$HOME/.venv-loja-virtual/bin/pip" install -q --disable-pip-version-check -r app/requirements-dev.txt
(cd app && "$HOME/.venv-loja-virtual/bin/python" -m pytest -q)

etapa "Testando e aplicando a infraestrutura (Terraform)"
cd "$RAIZ/terraform"
terraform init -input=false
if ! terraform fmt -check -recursive; then
  echo "Os arquivos listados acima estao fora do formato do Terraform. Corrija com: (cd terraform && terraform fmt -recursive)"
  exit 1
fi
terraform validate
terraform test
terraform plan -input=false "${VARIAVEIS[@]}" -out loja.tfplan
terraform apply -input=false loja.tfplan

RG="$(terraform output -raw resource_group)"
CLUSTER="$(terraform output -raw cluster)"
ACR="$(terraform output -raw registro)"
KV="$(terraform output -raw key_vault)"
BANCO_HOST="$(terraform output -raw banco_servidor)"
BANCO_USUARIO="$(terraform output -raw banco_usuario)"
BANCO_NOME="$(terraform output -raw banco_nome)"
FAIXA_DADOS="$(terraform output -raw faixa_dados)"
ID_APLICACAO="$(terraform output -raw identidade_aplicacao)"
KV_URL="$(terraform output -raw key_vault_url)"
ROTULO_DNS="$(terraform output -raw rotulo_dns)"
ENDERECO_LOJA="$(terraform output -raw endereco_loja)"
FQDN_LOJA="${ENDERECO_LOJA#https://}"
mapfile -t FONTES < <(terraform output -json ips_liberados | jq -r '.[]')
cd "$RAIZ"

etapa "Construindo a imagem no ACR (sem Docker no Cloud Shell)"
TAG="v$(date +%Y%m%d%H%M%S)"
az acr build --registry "$ACR" --image "loja:${TAG}" app
DIGEST="$(az acr repository show -n "$ACR" --image "loja:${TAG}" --query digest -o tsv)"
IMAGEM="${ACR}.azurecr.io/loja@${DIGEST}"
echo "Imagem fixada pelo digest: ${IMAGEM}"

etapa "Conectando ao cluster com a sua credencial do Entra ID"
if ! command -v kubelogin >/dev/null 2>&1; then
  echo "Instalando o kubelogin em ~/bin"
  mkdir -p "$HOME/bin"
  az aks install-cli --install-location "$HOME/bin/kubectl" --kubelogin-install-location "$HOME/bin/kubelogin" >/dev/null
  export PATH="$HOME/bin:$PATH"
fi
az aks get-credentials -g "$RG" -n "$CLUSTER" --overwrite-existing
kubelogin convert-kubeconfig -l azurecli
for _ in $(seq 1 60); do
  [[ "$(kubectl auth can-i '*' '*' --all-namespaces 2>/dev/null)" == "yes" ]] && break
  echo "Aguardando o papel Azure Kubernetes Service RBAC Cluster Admin valer..."
  sleep 10
done
for _ in $(seq 1 60); do
  kubectl get gatewayclass approuting-istio >/dev/null 2>&1 && break
  echo "Aguardando o Gateway API gerenciado ficar pronto..."
  sleep 10
done
kubectl get gatewayclass approuting-istio

etapa "Preparando os segredos do cluster (a senha do banco fica so no Key Vault)"
if ! CONTAS_DEMO="$(az keyvault secret show --vault-name "$KV" -n contas-demo --query value -o tsv 2>/dev/null)"; then
  CONTAS_DEMO=""
  for n in 1 2 3; do
    CONTAS_DEMO+="demo${n}@loja.exemplo:$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | cut -c1-16);"
  done
  az keyvault secret set --vault-name "$KV" -n contas-demo --value "$CONTAS_DEMO" --content-type "contas de demonstracao da loja" -o none
fi

kubectl apply -f k8s/namespace.yaml
kubectl -n loja create secret generic loja-config \
  --from-literal=LOJA_BANCO_HOST="$BANCO_HOST" \
  --from-literal=LOJA_BANCO_USUARIO="$BANCO_USUARIO" \
  --from-literal=LOJA_KEY_VAULT_URL="$KV_URL" \
  --from-literal=LOJA_BANCO_NOME="$BANCO_NOME" \
  --from-literal=LOJA_CHAVE_SESSAO="$(openssl rand -base64 48)" \
  --dry-run=client -o yaml | kubectl apply -f -
CERTIFICADO="$(mktemp -d)"
az keyvault secret download --vault-name "$KV" -n loja-tls -f "$CERTIFICADO/loja.pem"
openssl pkey -in "$CERTIFICADO/loja.pem" -out "$CERTIFICADO/chave.pem"
openssl x509 -in "$CERTIFICADO/loja.pem" -out "$CERTIFICADO/certificado.pem"
kubectl -n loja-gateway create secret tls loja-tls --cert="$CERTIFICADO/certificado.pem" --key="$CERTIFICADO/chave.pem" \
  --dry-run=client -o yaml | kubectl apply -f -
rm -rf "$CERTIFICADO"
kubectl -n loja create secret generic loja-demo \
  --from-literal=LOJA_CONTAS_DEMO="$CONTAS_DEMO" \
  --dry-run=client -o yaml | kubectl apply -f -

etapa "Aplicando os manifestos"
GERADOS="$(mktemp -d)"
trap 'rm -rf "$GERADOS"' EXIT
LINHAS_FONTES=""
for fonte in "${FONTES[@]}"; do
  LINHAS_FONTES+="        - ${fonte}"$'\n'
done
for arquivo in k8s/*.yaml; do
  destino="$GERADOS/$(basename "$arquivo")"
  sed -e "s#__IMAGEM__#${IMAGEM}#g" -e "s#__FAIXA_DADOS__#${FAIXA_DADOS}#g" \
    -e "s#__ROTULO_DNS__#${ROTULO_DNS}#g" -e "s#__FQDN_LOJA__#${FQDN_LOJA}#g" \
    -e "s#__ID_APLICACAO__#${ID_APLICACAO}#g" "$arquivo" > "$destino"
  awk -v linhas="${LINHAS_FONTES%$'\n'}" '{ if ($0 == "        - __FONTE_LIBERADA__") print linhas; else print }' "$destino" > "$destino.tmp"
  mv "$destino.tmp" "$destino"
done
kubectl -n loja delete job carga-dados --ignore-not-found
kubectl -n loja delete gateway loja --ignore-not-found
kubectl -n loja delete configmap loja-gateway-opcoes --ignore-not-found
kubectl -n loja delete secret loja-tls --ignore-not-found
kubectl -n loja delete networkpolicy gateway-recebe-trafego gateway-recebe-trafego-rotulo-istio --ignore-not-found
kubectl apply -f "$GERADOS/identidade.yaml"
kubectl apply -f "$GERADOS"

etapa "Populando a base (Job de carga)"
kubectl -n loja wait --for=condition=complete job/carga-dados --timeout=15m
kubectl -n loja logs job/carga-dados
kubectl -n loja delete secret loja-demo

etapa "Aguardando a aplicacao e o gateway"
kubectl -n loja rollout status deployment/loja --timeout=10m
IP_LOJA=""
for _ in $(seq 1 60); do
  IP_LOJA="$(kubectl -n loja-gateway get gateway loja -o jsonpath='{.status.addresses[0].value}' 2>/dev/null || true)"
  [[ -n "$IP_LOJA" ]] && break
  echo "Aguardando o IP publico do gateway..."
  sleep 10
done
if [[ -z "$IP_LOJA" ]]; then
  echo "O gateway nao recebeu IP em 10 minutos. Veja: kubectl -n loja-gateway describe gateway loja"
  exit 1
fi

etapa "Verificando"
for _ in $(seq 1 30); do
  CODIGO="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "${ENDERECO_LOJA}/saude" || true)"
  [[ "$CODIGO" == "200" ]] && break
  echo "Aguardando ${ENDERECO_LOJA}/saude responder (ultimo codigo: ${CODIGO:-sem resposta})..."
  sleep 10
done
echo "Saude da loja pelo gateway, em HTTPS: HTTP ${CODIGO}"
echo "HTTP redireciona para: $(curl -s -o /dev/null -w '%{redirect_url}' --max-time 5 "http://${FQDN_LOJA}/" || true)"
kubectl -n loja get deployment,hpa,pdb,httproute
kubectl -n loja-gateway get gateway

echo
echo "Loja no ar: ${ENDERECO_LOJA}  (IP ${IP_LOJA})"
echo "O certificado e autoassinado pelo Key Vault: o navegador mostra um aviso, que e esperado sem dominio proprio."
echo "So o IP do Cloud Shell e o ip_liberado alcancam a loja, a API do cluster, o banco e o Key Vault."
echo
echo "Contas de demonstracao (tambem guardadas no Key Vault ${KV}, segredo contas-demo):"
tr ';' '\n' <<< "$CONTAS_DEMO" | sed '/^$/d' | sed 's/:/  senha: /; s/^/  /'
