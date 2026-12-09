# Loja virtual: landing zone de aplicação na AWS

A mesma loja fictícia **Arquitetando Utilidades** da Azure, agora em EKS e Aurora PostgreSQL, numa VPC dedicada `loja-virtual` ligada ao hub da plataforma AWS. A imagem é a mesma: o código fica em `azure/loja-virtual/app` e lê a senha do banco do Key Vault ou do Secrets Manager, conforme a nuvem.

Tudo sobe com um comando no AWS CloudShell, sobre a landing zone de plataforma já implantada.

## Arquitetura da demonstração

![Arquitetura da demonstração na AWS, fase 1](docs/arquitetura-da-demo.gif)

O que o `implantar.sh` cria de fato: sem Transit Gateway, Network Firewall nem WAF, que só aparecem na [arquitetura de referência](../plataforma/README.md#visão-geral).

## O que é criado

| Peça | Recurso | Detalhe |
| --- | --- | --- |
| Landing zone de aplicação | `rg-arquitetandoanuvem-loja-virtual-sae1` | AWS Resource Group que reúne tudo com `LandingZone = loja-virtual` |
| Rede | `vpc-arquitetandoanuvem-loja-virtual-sae1` (10.12.0.0/16) | Duas zonas; sub-redes públicas (ALB e NAT) 10.12.0.0/24 e 10.12.1.0/24, privadas (nós) 10.12.4.0/22 e 10.12.8.0/22, de dados 10.12.20.0/24 e 10.12.21.0/24; um NAT Gateway; peering com a VPC hub e rotas dos dois lados; flow logs dos pacotes rejeitados |
| Cluster | `eks-arquitetandoanuvem-loja` | Plano de controle gerenciado (o "master") e managed node group de 2 nós `t3.medium`; API só com IAM (access entries, modo `API`); VPC CNI com network policy nativa; Secrets do Kubernetes criptografados com KMS |
| Entrada | ALB criado pelo AWS Load Balancer Controller a partir do Gateway API | HTTPS na porta 443 com certificado do ACM, redirecionamento 301 da porta 80, alvos nos IPs dos pods |
| Aplicação | Deployment `loja` | HPA de 2 a 4 réplicas, por CPU (70%) e memória (80%), espalhadas pelas duas zonas |
| Imagem | ECR `arquitetandoanuvem-loja` | Tags imutáveis, scan na entrada, KMS, mantém as 5 últimas; construída com Docker no CloudShell e usada pelo digest |
| Banco | `aurora-arquitetandoanuvem-loja` | Aurora PostgreSQL Serverless v2 (16), uma instância, de 0 a 2 ACU, pausa sozinho depois de 10 minutos parado; TLS obrigatório |
| Segredos | Secrets Manager | Senha do banco gerada e guardada pelo próprio Aurora; contas demo em `arquitetandoanuvem-loja-contas-demo` |
| Identidade da aplicação | Role `arquitetandoanuvem-loja-aplicacao` | EKS Pod Identity ligado ao ServiceAccount `loja/loja`; só pode ler o segredo do banco |
| Criptografia | KMS `alias/arquitetandoanuvem-loja` | Uma chave com rotação para logs, imagens, banco, Performance Insights e Secrets do Kubernetes |
| Logs | CloudWatch Logs, na área de segurança | Plano de controle do EKS (todos os tipos), contêineres (Container Insights), PostgreSQL e flow logs; 30 dias; tags `LandingZone = plataforma`, `Area = seguranca`, `Origem = loja-virtual`, para aparecer no resource group de segurança |

## Segurança

Só dois IPs alcançam a loja, a API do cluster e o banco: o do CloudShell, descoberto na hora com `curl -4 -s ifconfig.me`, e um IP extra opcional, na variável `ip_liberado`.

| Ponto de entrada | Como fica fechado |
| --- | --- |
| API do Kubernetes | Endpoint público só com os dois IPs, endpoint privado para os nós; login só por IAM, com access entry para quem roda o Terraform pelo ARN do role (não da sessão) e `AmazonEKSClusterAdminPolicy` |
| ALB | `sourceRanges` da `LoadBalancerConfiguration` viram o security group do ALB, só com os dois IPs nas portas 80 e 443; política TLS 1.3 |
| Banco | Security group com a porta 5432 só para os nós do cluster e os dois IPs; dentro da VPC o nome resolve para o IP privado |
| Senha do banco | Só no Secrets Manager. A loja e o Job de carga a leem ao subir com o Pod Identity, sem chave guardada no cluster |
| Nós | IMDSv2 obrigatório com limite de 1 salto, para os pods não usarem o role do nó; disco criptografado |
| Controller do ALB e observabilidade | Cada um com o próprio role de Pod Identity |
| Tráfego entre pods | Network policies da VPC CNI: entrada negada por padrão; a loja só recebe das sub-redes do ALB e só sai para DNS, banco, agente do Pod Identity e HTTPS |
| Pods e imagem | Os mesmos controles da Azure: Pod Security `restricted`, usuário 10001, raiz somente leitura, sem capabilities, sem token montado, limites, PodDisruptionBudget, imagem em dois estágios sem `pip` |

O IP do CloudShell muda a cada sessão. Quando mudar, rode o `implantar.sh` de novo.

A loja responde em HTTPS no nome DNS do próprio ALB. Sem domínio próprio, o certificado é autoassinado, gerado pelo script com openssl e importado no ACM; a chave privada não passa pelo estado do Terraform. O navegador mostra um aviso, e isso é esperado.

## Antes de começar

- A landing zone de plataforma AWS precisa estar aplicada pelo Terraform (`aws/plataforma/terraform`). O script confere a VPC hub.
- É preciso permissão de administrador na conta: o Terraform cria roles, políticas, KMS e o cluster.
- O CloudShell precisa ter Docker. Se o `implantar.sh` avisar que não tem, use um ambiente do CloudShell em outra região com Docker; a implantação continua em `sa-east-1`.
- Para dar acesso de admin do cluster a outros roles, informe os ARNs em `administradores_cluster`.
- Para liberar um IP além do CloudShell, copie `terraform/terraform.tfvars.exemplo` para `terraform/terraform.tfvars` ou exporte `IP_LIBERADO`.

## Implantar

```bash
cd deploy-producao/aws/loja-virtual
bash implantar.sh
```

O script roda tudo sem pedir nada:

1. Confere a conta, instala o Terraform e o Helm em `~/bin` se faltarem, descobre o IP do CloudShell e confere a VPC hub.
2. Roda os testes da aplicação (pytest) num contêiner Python 3.12, porque o Python do CloudShell é mais antigo.
3. Roda `terraform init`, `fmt -check`, `validate`, `test`, `plan` e `apply`.
4. Gera e importa o certificado no ACM, se ainda não existir.
5. Constrói a imagem com Docker, envia ao ECR e fixa o digest.
6. Conecta ao cluster com `aws eks update-kubeconfig`, instala os CRDs do Gateway API e do controller e o AWS Load Balancer Controller (Helm, com o Gateway API do ALB ligado).
7. Cria as contas demo no Secrets Manager (se não existirem) e os Secrets do cluster, renderiza os manifestos e aplica.
8. Espera o Job de carga, o rollout e o ALB, confere `/saude` em HTTPS e o redirecionamento do HTTP, e imprime a URL e as contas demo.

## Testes

| Onde | O que garante |
| --- | --- |
| `terraform/tests/loja.tftest.hcl` | VPC dedicada com peering e rotas, um NAT, tags do ALB; EKS com 2 `t3.medium`, API restrita e só IAM, todos os logs, network policy, IMDSv2; Pod Identity só no segredo; Aurora Serverless v2 de 0 a 2 ACU, sem réplica, senha gerenciada, TLS; banco e ALB só para os dois IPs; ECR imutável; logs com 30 dias e KMS na área de segurança; recusa de IP vazio, inválido, 0.0.0.0 e faixa sobreposta |
| `azure/loja-virtual/app/tests/test_conteineres.py` | As regras de contêiner valem para os manifestos das duas nuvens |
| `azure/loja-virtual/app/tests/test_manifestos_aws.py` | Gateway do ALB, `LoadBalancerConfiguration` com os IPs e o certificado, redirecionamento, alvos por IP, network policies com o agente do Pod Identity |
| `azure/loja-virtual/app/tests/test_config.py` | Leitura da senha pelo Secrets Manager |

## Carga e HPA

```bash
bash gerar-carga.sh 180
```

## Logs

No console do CloudWatch, em Logs Insights, escolha os log groups:

- `/aws/eks/eks-arquitetandoanuvem-loja/cluster`: auditoria da API (`filter @logStream like /kube-apiserver-audit/`)
- `/aws/containerinsights/eks-arquitetandoanuvem-loja/application`: logs da loja e do Job de carga
- `/aws/rds/cluster/aurora-arquitetandoanuvem-loja/postgresql`: conexões, DDL e consultas acima de 1 segundo
- `/aws/vpc/arquitetandoanuvem-loja-virtual/rejeitados`: pacotes rejeitados na VPC

## Custo

Estimativa em `sa-east-1`, a conferir na calculadora da AWS: cerca de US$ 0,48 por hora com tudo ligado (EKS 0,10; 2 nós 0,13; NAT 0,09; ALB 0,04; Aurora ativo em 0,5 ACU 0,10; IPs públicos 0,02), mais US$ 1 por mês da chave KMS. Enquanto a loja estiver no ar, as sondas de saúde mantêm o Aurora acordado.

## Destruir

```bash
bash destruir.sh
```

Pede `sim`, apaga os namespaces para o controller remover o ALB, desinstala o controller, roda `terraform destroy` e remove o certificado do ACM e as contas demo.

## Pontos de atenção

- Reaplicar a plataforma AWS remove a rota do hub para a loja, porque a tabela do hub declara as rotas dentro do próprio recurso. Rode o `implantar.sh` da loja de novo depois.
- O Aurora gira a senha mestre a cada 7 dias. Pods que já estão rodando continuam com as conexões abertas, mas novas conexões falham até um `kubectl -n loja rollout restart deployment/loja`.
- A política IAM do Load Balancer Controller (`terraform/politicas/load-balancer-controller.json`) é a oficial do projeto, copiada da branch principal.
