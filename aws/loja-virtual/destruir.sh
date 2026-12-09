#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
RAIZ="$(pwd)"
PREFIXO="arquitetandoanuvem"
REGIAO="${AWS_REGION:-sa-east-1}"
export AWS_REGION="$REGIAO" AWS_DEFAULT_REGION="$REGIAO"
DOMINIO_CERTIFICADO="loja-virtual.${PREFIXO}.local"
SEGREDO_CONTAS="${PREFIXO}-loja-contas-demo"
CLUSTER="eks-${PREFIXO}-loja"
export PATH="$HOME/bin:$PATH"

read -r -p "Remover a loja virtual inteira (a plataforma continua)? Digite 'sim' para confirmar: " resposta
if [[ "$resposta" != "sim" ]]; then
  echo "Nada foi removido."
  exit 0
fi

echo "==> Removendo o Gateway para o controller apagar o ALB"
if aws eks describe-cluster --name "$CLUSTER" >/dev/null 2>&1; then
  aws eks update-kubeconfig --name "$CLUSTER" --region "$REGIAO" >/dev/null
  kubectl delete namespace loja-gateway --ignore-not-found --timeout=5m || true
  kubectl delete namespace loja --ignore-not-found --timeout=5m || true
  for _ in $(seq 1 30); do
    RESTANTES="$(aws elbv2 describe-load-balancers --query "LoadBalancers[?VpcId=='$(aws eks describe-cluster --name "$CLUSTER" --query cluster.resourcesVpcConfig.vpcId --output text)'].LoadBalancerArn" --output text)"
    [[ -z "$RESTANTES" ]] && break
    echo "Aguardando o ALB ser removido..."
    sleep 10
  done
  helm uninstall aws-load-balancer-controller -n kube-system 2>/dev/null || true
fi

echo "==> Removendo a infraestrutura (Terraform)"
cd "$RAIZ/terraform"
IP_CLOUD_SHELL="$(curl -4 -s --max-time 10 ifconfig.me)"
VARIAVEIS=(-var "ip_cloud_shell=${IP_CLOUD_SHELL}" -var "regiao=${REGIAO}")
if [[ -n "${IP_LIBERADO:-}" ]]; then
  VARIAVEIS+=(-var "ip_liberado=${IP_LIBERADO}")
fi
terraform init -input=false
terraform destroy -input=false -auto-approve "${VARIAVEIS[@]}"

echo "==> Removendo o certificado e as contas demo"
for arn in $(aws acm list-certificates --query "CertificateSummaryList[?DomainName=='${DOMINIO_CERTIFICADO}'].CertificateArn" --output text); do
  aws acm delete-certificate --certificate-arn "$arn"
done
aws secretsmanager delete-secret --secret-id "$SEGREDO_CONTAS" --force-delete-without-recovery >/dev/null 2>&1 || true
echo "Loja removida."
