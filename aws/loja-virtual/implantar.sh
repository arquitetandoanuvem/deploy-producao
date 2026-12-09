#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
RAIZ="$(pwd)"
APP="$(cd "$RAIZ/../../azure/loja-virtual/app" && pwd)"
PREFIXO="arquitetandoanuvem"
REGIAO="${AWS_REGION:-sa-east-1}"
export AWS_REGION="$REGIAO" AWS_DEFAULT_REGION="$REGIAO"
DOMINIO_CERTIFICADO="loja-virtual.${PREFIXO}.local"
SEGREDO_CONTAS="${PREFIXO}-loja-contas-demo"
GATEWAY_API_VERSAO="${GATEWAY_API_VERSAO:-v1.5.0}"
export PATH="$HOME/bin:$PATH"

etapa() { echo; echo "==> $1"; }

etapa "Conferindo a conta, as ferramentas e o IP do CloudShell"
aws sts get-caller-identity --query "{conta:Account, identidade:Arn}" --output table
if ! command -v terraform >/dev/null 2>&1; then
  bash "$RAIZ/../plataforma/comum/instalar-terraform.sh"
fi
if ! docker info >/dev/null 2>&1; then
  echo "O Docker nao esta disponivel neste CloudShell. Use um ambiente do CloudShell em uma regiao com Docker."
  exit 1
fi
if ! command -v helm >/dev/null 2>&1; then
  echo "Instalando o Helm em ~/bin"
  mkdir -p "$HOME/bin"
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | HELM_INSTALL_DIR="$HOME/bin" USE_SUDO=false bash
fi

IP_CLOUD_SHELL="$(curl -4 -s --max-time 10 ifconfig.me)"
if [[ ! "$IP_CLOUD_SHELL" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Nao foi possivel descobrir o IP do CloudShell (resposta: '$IP_CLOUD_SHELL')."
  exit 1
fi
echo "IP do CloudShell: $IP_CLOUD_SHELL"

VARIAVEIS=(-var "ip_cloud_shell=${IP_CLOUD_SHELL}" -var "regiao=${REGIAO}")
if [[ -n "${IP_LIBERADO:-}" ]]; then
  VARIAVEIS+=(-var "ip_liberado=${IP_LIBERADO}")
fi

if [[ -z "$(aws ec2 describe-vpcs --filters "Name=tag:Name,Values=vpc-${PREFIXO}-hub-sae1" --query 'Vpcs[0].VpcId' --output text | grep -v None)" ]]; then
  echo "A VPC hub da plataforma nao existe. Aplique antes a landing zone de plataforma (aws/plataforma/terraform)."
  exit 1
fi

etapa "Testando a aplicacao (pytest em conteiner Python 3.12)"
REPOSITORIO_LOCAL="$(cd "$RAIZ/../.." && pwd)"
docker run --rm -v "$REPOSITORIO_LOCAL:/repo:ro" -w /repo/azure/loja-virtual/app -e PYTHONDONTWRITEBYTECODE=1 -e PIP_ROOT_USER_ACTION=ignore \
  python:3.12-slim-bookworm sh -c "pip install -q --disable-pip-version-check -r requirements-dev.txt && python -m pytest -q -p no:cacheprovider"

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

CLUSTER="$(terraform output -raw cluster)"
VPC="$(terraform output -raw vpc)"
REPOSITORIO="$(terraform output -raw repositorio)"
BANCO_HOST="$(terraform output -raw banco_servidor)"
BANCO_USUARIO="$(terraform output -raw banco_usuario)"
BANCO_NOME="$(terraform output -raw banco_nome)"
SEGREDO_BANCO="$(terraform output -raw segredo_banco)"
mapfile -t FAIXAS_DADOS < <(terraform output -json faixa_dados | jq -r '.[]')
mapfile -t FAIXAS_PUBLICAS < <(terraform output -json faixas_publicas | jq -r '.[]')
mapfile -t FONTES < <(terraform output -json fontes_liberadas | jq -r '.[]')
cd "$RAIZ"

etapa "Certificado autoassinado no ACM (a chave privada nao fica no estado do Terraform)"
CERTIFICADO_ACM="$(aws acm list-certificates --query "CertificateSummaryList[?DomainName=='${DOMINIO_CERTIFICADO}'].CertificateArn | [0]" --output text)"
if [[ -z "$CERTIFICADO_ACM" || "$CERTIFICADO_ACM" == "None" ]]; then
  TEMPORARIO="$(mktemp -d)"
  openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=${DOMINIO_CERTIFICADO}" \
    -addext "subjectAltName=DNS:${DOMINIO_CERTIFICADO}" -addext "extendedKeyUsage=serverAuth" \
    -keyout "$TEMPORARIO/chave.pem" -out "$TEMPORARIO/certificado.pem" 2>/dev/null
  CERTIFICADO_ACM="$(aws acm import-certificate --certificate "fileb://$TEMPORARIO/certificado.pem" \
    --private-key "fileb://$TEMPORARIO/chave.pem" \
    --tags Key=LandingZone,Value=loja-virtual Key=CentroCusto,Value=loja-virtual Key=Ambiente,Value=demo Key=GerenciadoPor,Value=implantar.sh \
    --query CertificateArn --output text)"
  rm -rf "$TEMPORARIO"
fi
echo "Certificado: $CERTIFICADO_ACM"

etapa "Construindo a imagem com Docker e enviando ao ECR"
TAG="v$(date +%Y%m%d%H%M%S)"
aws ecr get-login-password | docker login --username AWS --password-stdin "${REPOSITORIO%%/*}"
docker build -t "${REPOSITORIO}:${TAG}" "$APP"
docker push "${REPOSITORIO}:${TAG}"
DIGEST="$(aws ecr describe-images --repository-name "${REPOSITORIO#*/}" --image-ids imageTag="$TAG" --query 'imageDetails[0].imageDigest' --output text)"
IMAGEM="${REPOSITORIO}@${DIGEST}"
echo "Imagem fixada pelo digest: ${IMAGEM}"

etapa "Conectando ao cluster com a sua identidade IAM"
aws eks update-kubeconfig --name "$CLUSTER" --region "$REGIAO"
for _ in $(seq 1 30); do
  [[ "$(kubectl auth can-i '*' '*' --all-namespaces 2>/dev/null)" == "yes" ]] && break
  echo "Aguardando a access entry valer..."
  sleep 10
done

etapa "Instalando o Gateway API e o AWS Load Balancer Controller"
helm repo add eks https://aws.github.io/eks-charts >/dev/null 2>&1 || true
helm repo update eks >/dev/null
LBC_VERSAO="$(helm show chart eks/aws-load-balancer-controller | awk '/^appVersion:/ {print $2}')"
echo "Load Balancer Controller ${LBC_VERSAO}, Gateway API ${GATEWAY_API_VERSAO}"
kubectl apply --server-side=true -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSAO}/standard-install.yaml"
kubectl apply --server-side=true -f "https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/refs/tags/${LBC_VERSAO}/config/crd/gateway/gateway-crds.yaml"
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller -n kube-system \
  --set clusterName="$CLUSTER" --set region="$REGIAO" --set vpcId="$VPC" \
  --set serviceAccount.create=true --set serviceAccount.name=aws-load-balancer-controller \
  --set controllerConfig.featureGates.ALBGatewayAPI=true --wait --timeout 10m

etapa "Preparando os segredos do cluster (a senha do banco fica so no Secrets Manager)"
if ! CONTAS_DEMO="$(aws secretsmanager get-secret-value --secret-id "$SEGREDO_CONTAS" --query SecretString --output text 2>/dev/null)"; then
  CONTAS_DEMO=""
  for n in 1 2 3; do
    CONTAS_DEMO+="demo${n}@loja.exemplo:$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | cut -c1-16);"
  done
  aws secretsmanager create-secret --name "$SEGREDO_CONTAS" --description "Contas de demonstracao da loja" \
    --secret-string "$CONTAS_DEMO" --tags Key=LandingZone,Value=loja-virtual Key=CentroCusto,Value=loja-virtual Key=Ambiente,Value=demo >/dev/null
fi

kubectl apply -f k8s/namespace.yaml
kubectl -n loja create secret generic loja-config \
  --from-literal=LOJA_BANCO_HOST="$BANCO_HOST" \
  --from-literal=LOJA_BANCO_USUARIO="$BANCO_USUARIO" \
  --from-literal=LOJA_BANCO_NOME="$BANCO_NOME" \
  --from-literal=LOJA_SEGREDO_AWS="$SEGREDO_BANCO" \
  --from-literal=AWS_REGION="$REGIAO" \
  --from-literal=LOJA_CHAVE_SESSAO="$(openssl rand -base64 48)" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n loja create secret generic loja-demo \
  --from-literal=LOJA_CONTAS_DEMO="$CONTAS_DEMO" \
  --dry-run=client -o yaml | kubectl apply -f -

etapa "Aplicando os manifestos"
GERADOS="$(mktemp -d)"
trap 'rm -rf "$GERADOS"' EXIT
LINHAS_FONTES=""
for fonte in "${FONTES[@]}"; do
  LINHAS_FONTES+="    - ${fonte}"$'\n'
done
for arquivo in k8s/*.yaml; do
  destino="$GERADOS/$(basename "$arquivo")"
  sed -e "s#__IMAGEM__#${IMAGEM}#g" -e "s#__CERTIFICADO_ACM__#${CERTIFICADO_ACM}#g" \
    -e "s#__FAIXA_DADOS_1__#${FAIXAS_DADOS[0]}#g" -e "s#__FAIXA_DADOS_2__#${FAIXAS_DADOS[1]}#g" \
    -e "s#__FAIXA_PUBLICA_1__#${FAIXAS_PUBLICAS[0]}#g" -e "s#__FAIXA_PUBLICA_2__#${FAIXAS_PUBLICAS[1]}#g" \
    "$arquivo" > "$destino"
  awk -v linhas="${LINHAS_FONTES%$'\n'}" '{ if ($0 == "    - __FONTE_LIBERADA__") print linhas; else print }' "$destino" > "$destino.tmp"
  mv "$destino.tmp" "$destino"
done
kubectl -n loja delete job carga-dados --ignore-not-found
kubectl apply -f "$GERADOS/identidade.yaml"
kubectl apply -f "$GERADOS"

etapa "Populando a base (Job de carga; o Aurora pode levar alguns segundos para sair da pausa)"
kubectl -n loja wait --for=condition=complete job/carga-dados --timeout=15m
kubectl -n loja logs job/carga-dados
kubectl -n loja delete secret loja-demo

etapa "Aguardando a aplicacao e o ALB"
kubectl -n loja rollout status deployment/loja --timeout=10m
ENDERECO_ALB=""
for _ in $(seq 1 60); do
  ENDERECO_ALB="$(kubectl -n loja-gateway get gateway loja -o jsonpath='{.status.addresses[0].value}' 2>/dev/null || true)"
  [[ -n "$ENDERECO_ALB" ]] && break
  echo "Aguardando o ALB..."
  sleep 10
done
if [[ -z "$ENDERECO_ALB" ]]; then
  echo "O ALB nao ficou pronto em 10 minutos. Veja: kubectl -n loja-gateway describe gateway loja"
  echo "e: kubectl -n kube-system logs deployment/aws-load-balancer-controller"
  exit 1
fi
ENDERECO_LOJA="https://${ENDERECO_ALB}"

etapa "Verificando"
CODIGO=""
for _ in $(seq 1 40); do
  CODIGO="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "${ENDERECO_LOJA}/saude" || true)"
  [[ "$CODIGO" == "200" ]] && break
  echo "Aguardando ${ENDERECO_LOJA}/saude responder (ultimo codigo: ${CODIGO:-sem resposta})..."
  sleep 15
done
echo "Saude da loja pelo ALB, em HTTPS: HTTP ${CODIGO}"
echo "HTTP redireciona para: $(curl -s -o /dev/null -w '%{redirect_url}' --max-time 5 "http://${ENDERECO_ALB}/" || true)"
kubectl -n loja get deployment,hpa,pdb,httproute
kubectl -n loja-gateway get gateway

echo
echo "Loja no ar: ${ENDERECO_LOJA}"
echo "O certificado e autoassinado e importado no ACM: o navegador mostra um aviso, que e esperado sem dominio proprio."
echo "So o IP do CloudShell e o ip_liberado alcancam a loja, a API do cluster e o banco."
echo
echo "Contas de demonstracao (tambem guardadas no Secrets Manager, segredo ${SEGREDO_CONTAS}):"
tr ';' '\n' <<< "$CONTAS_DEMO" | sed '/^$/d' | sed 's/:/  senha: /; s/^/  /'
