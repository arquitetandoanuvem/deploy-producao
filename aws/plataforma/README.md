# Landing zone de plataforma na AWS

A mesma landing zone de plataforma da pasta `azure/`, numa única conta AWS, na região São Paulo (`sa-east-1`). A divisão em áreas segue a [AWS Security Reference Architecture](https://docs.aws.amazon.com/prescriptive-guidance/latest/security-reference-architecture/log-archive.html), que recomenda uma conta por área; aqui cada área vira um AWS Resource Group.

A landing zone pode ser implementada usando Terraform ou CloudFormation. Use uma ou outra, nunca as duas ao mesmo tempo, porque criam os mesmos nomes.

## Visão geral

![Landing zones AWS com a loja virtual e o on-premises via VPN](docs/landing-zones-aws.gif)

Arquitetura de referência de exemplo, próxima de um ambiente real: Transit Gateway com VPN site-to-site, AWS Network Firewall numa VPC de inspeção, a loja virtual numa conta workload com AWS WAF no ALB e a migração de um PostgreSQL local para o Aurora com o AWS DMS. O código deste repositório é uma versão simplificada, para fins didáticos.

![Versão simplificada da Landing zone AWS com a loja virtual](docs/demo-aws-fase1.gif)
O código deste repositório é uma versão simplificada da arquitetura, usada para fins didáticos.

![Deploy via GitHub Actions com OIDC, Checkov e OPA](docs/deploy-github-actions.gif)

O deploy de referência usa GitHub Actions sem chaves de acesso: cada job troca o token OIDC do GitHub por uma role IAM de menor privilégio, o Checkov analisa o código, o OPA avalia o plano do Terraform, o environment de produção exige aprovação e as SCPs são a última barreira.

O deploy na demonstração é feito por meio de um script chamada implantar.sh. Ele simula as etapas de execução um pipeline (init, fmt, validate, test, plan, apply).

## Como cada componenete funciona

| Na Azure | Na AWS, nesta demo | Na AWS com várias contas |
| --- | --- | --- |
| Assinatura | Conta | Uma conta por área, dentro de OUs do AWS Organizations |
| Resource group por área | AWS Resource Group por tag (`LandingZone` + `Area`) | Conta por área |
| Azure Policy (regiões e tags) | Policies IAM de guarda-corpo, anexadas aos grupos das equipes | Service Control Policies (SCPs) e tag policies |
| VNet e sub-redes | VPC e sub-redes | Idem, em contas de rede |
| NSG | Security group | Idem |
| Peering de VNets | VPC peering, com rotas nos dois sentidos | Transit Gateway |
| Grupos do Entra ID | Grupos do IAM | Grupos do IAM Identity Center |
| Bicep | CloudFormation | Idem, com StackSets |

A diferença mais importante está nos guarda-corpos (do inglês, guardrails). A Azure Policy vale para todos na assinatura. As policies IAM desta demo valem só para quem está nos grupos das equipes; o administrador que implanta a landing zone não é afetado. Numa organização com várias contas, o papel delas é feito pelas SCPs, que valem para todos na conta-membro.

## O que é criado

| Área | Resource group | O que vai abrigar |
| --- | --- | --- |
| Gerenciamento | `rg-arquitetandoanuvem-gerenciamento-sae1` | Alertas, orçamentos e automação da plataforma |
| Segurança | `rg-arquitetandoanuvem-seguranca-sae1` | Arquivo de logs e auditoria, como a conta Log Archive |
| Identidade | `rg-arquitetandoanuvem-identidade-sae1` | Ferramentas de gerenciamento de identidades |
| Conectividade | `rg-arquitetandoanuvem-conectividade-sae1` | Rede hub, DNS e conectividade híbrida |

Um AWS Resource Group não guarda recursos: ele reúne, por consulta de tags, tudo o que tem `LandingZone = plataforma` e a `Area` dele. Por isso a rede, marcada com `Area = conectividade`, aparece sozinha no grupo de conectividade.

Guarda-corpos (policies IAM gerenciadas):

| Policy | Efeito |
| --- | --- |
| `arquitetandoanuvem-regioes-permitidas` | Nega qualquer ação fora de `sa-east-1`, exceto serviços globais como IAM, Route 53 e CloudFront |
| `arquitetandoanuvem-tags-obrigatorias` | Nega criar VPC, sub-rede, security group ou resource group sem as tags `LandingZone`, `CentroCusto` e `Ambiente` |

Rede hub-spoke (área de conectividade, zona `sa-east-1a`):

| Recurso | Nome | Faixa |
| --- | --- | --- |
| VPC do hub | `vpc-arquitetandoanuvem-hub-sae1` | 10.10.0.0/16 |
| Sub-rede reservada para o AWS Network Firewall | `snet-arquitetandoanuvem-firewall-sae1` | 10.10.0.0/26 |
| Sub-rede reservada para o Transit Gateway | `snet-arquitetandoanuvem-transit-sae1` | 10.10.0.64/27 |
| Sub-rede de serviços compartilhados | `snet-arquitetandoanuvem-compartilhada-sae1` | 10.10.1.0/24 |
| VPC spoke | `vpc-arquitetandoanuvem-spoke-sae1` | 10.11.0.0/16 |
| Sub-rede de aplicação | `snet-arquitetandoanuvem-app-sae1` | 10.11.1.0/24 |
| Sub-rede de dados | `snet-arquitetandoanuvem-dados-sae1` | 10.11.2.0/24 |
| Security groups | `secgrp-arquitetandoanuvem-{compartilhada,app,dados}-sae1` | Entrada só de 10.10.0.0/16 e 10.11.0.0/16; saída liberada |
| VPC peering | `pcx-arquitetandoanuvem-hub-spoke-sae1` | Com uma tabela de rotas por VPC apontando para o outro lado |

As faixas são diferentes das da Azure (10.0 e 10.1) de propósito: assim as duas nuvens podem ser interligadas depois sem conflito de endereços. As VPCs não têm internet gateway, então nada fica exposto. A AWS não aceita nomes de security group começando com `sg-`, por isso o prefixo `secgrp-`.

Custo: praticamente zero. Resource groups, policies IAM, VPCs, sub-redes, security groups, tabelas de rotas e o peering não são cobrados; o tráfego entre as VPCs pelo peering é cobrado por GB, e sem tráfego não há cobrança. O Transit Gateway foi deixado de fora porque cobra por hora.

## Antes de começar

- Abra o AWS CloudShell no console. Os scripts usam `sa-east-1`, qualquer que seja a região do console.
- É preciso um usuário ou papel com permissão de administrador na conta.
- Envie o zip deste repositório ao CloudShell (Ações > Carregar arquivo) e descompacte:

```bash
unzip deploy-producao.zip && cd deploy-producaos/azure/plataforma
```

## Opção 1: Terraform

O CloudShell não traz o Terraform. O script abaixo instala a versão mais recente em `~/bin`, que persiste entre sessões:

```bash
bash comum/instalar-terraform.sh
export PATH="$HOME/bin:$PATH"
```

Depois:

```bash
bash terraform/implantar.sh
```

O script roda `init`, `fmt -check`, `validate`, `terraform test` e `plan`, e pede confirmação antes do `apply`. O estado fica em `terraform/terraform.tfstate`, no `$HOME` do CloudShell, que tem 1 GB persistente. Não apague esse arquivo enquanto a landing zone existir.

Para destruir: `bash terraform/destruir.sh`. Ele pede `sim`, recusa se a loja virtual ainda existir, remove os grupos das equipes (as policies anexadas impediriam o destroy) e roda `terraform destroy`.

Os testes ficam em `terraform/tests/plataforma.tftest.hcl` e usam um provider simulado, sem credenciais nem recursos reais. Cobrem as quatro áreas, as tags, os dois guarda-corpos e a rede, e verificam que o plano é barrado com região ou zona fora da lista, tag exigida que os recursos não têm, prefixo fora do padrão, tags vazias e faixas sobrepostas ou que não são /16.

## Opção 2: CloudFormation

```bash
bash cloudformation/implantar.sh
```

O script instala o `cfn-lint` se precisar e roda, nesta ordem, o linter, o `validate-template`, os testes e um change set, que faz o papel do `what-if`. Depois pede confirmação antes de executar.

Para destruir:

```bash
bash cloudformation/destruir.sh
```

Ele pede `sim`, recusa se a loja virtual ainda existir, remove os grupos das equipes e apaga o stack, esperando o fim.

Os testes ficam em `cloudformation/tests/testar.sh` e usam a AWS sem criar nada. Um change set de teste mostra as propriedades de cada recurso, e o `jq` confere as mesmas regras dos testes do Terraform. Depois, o script tenta criar um change set com um valor errado de cada vez e exige que a AWS o recuse pelo motivo certo. As regras ficam no próprio template: `AllowedPattern` nos parâmetros e a seção `Rules`, com as mesmas mensagens do Terraform.

Uma diferença em relação ao Terraform: no CloudFormation as três tags obrigatórias são fixas no template, porque ele não repete blocos a partir de uma lista sem transformações extras.

## Grupos das equipes

`comum/criar-grupos.sh` cria os grupos do IAM das três equipes e anexa a eles os dois guarda-corpos. Rode depois de implantar a landing zone:

```bash
bash comum/criar-grupos.sh
```

| Grupo | Equipe |
| --- | --- |
| `grp-arquitetandoanuvem-plataforma` | Plataforma |
| `grp-arquitetandoanuvem-seguranca` | Segurança |
| `grp-arquitetandoanuvem-redes` | Redes |

Para criar um grupo avulso e anexar um guarda-corpo, os comandos são:

```bash
aws iam create-group --group-name grp-arquitetandoanuvem-redes --path /arquitetandoanuvem/
aws iam attach-group-policy --group-name grp-arquitetandoanuvem-redes \
  --policy-arn arn:aws:iam::<conta>:policy/arquitetandoanuvem-regioes-permitidas
```

Os grupos ainda não dão permissão nenhuma: só carregam as negações. As permissões de cada equipe entram num passo seguinte. Para remover os três grupos: `bash comum/criar-grupos.sh --remover`. Os scripts `destruir.sh` já removem os grupos antes, porque uma policy anexada a um grupo não pode ser apagada.

## Conferir o resultado

```bash
aws resource-groups list-groups --region sa-east-1 --query "GroupIdentifiers[?starts_with(GroupName,'rg-arquitetandoanuvem')].GroupName" --output table
aws resource-groups list-group-resources --region sa-east-1 --group rg-arquitetandoanuvem-conectividade-sae1 --query "Resources[].Identifier.ResourceType" --output table
aws iam list-policies --scope Local --query "Policies[?starts_with(PolicyName,'arquitetandoanuvem')].PolicyName" --output table
aws ec2 describe-vpcs --region sa-east-1 --filters Name=tag:LandingZone,Values=plataforma --query "Vpcs[].{nome:Tags[?Key=='Name']|[0].Value, faixa:CidrBlock}" --output table
aws ec2 describe-vpc-peering-connections --region sa-east-1 --filters Name=tag:LandingZone,Values=plataforma --query "VpcPeeringConnections[].Status.Code" --output text
```

No console: Resource Groups & Tag Editor > Saved resource groups, e VPC > Your VPCs.

## Ver os guarda-corpos funcionando

Os guarda-corpos só valem para quem está nos grupos. Para ver as negações sem criar um usuário, use o simulador de policies do IAM:

```bash
conta=$(aws sts get-caller-identity --query Account --output text)
aws iam simulate-custom-policy --policy-input-list "$(aws iam get-policy-version \
  --policy-arn arn:aws:iam::${conta}:policy/arquitetandoanuvem-regioes-permitidas \
  --version-id v1 --query PolicyVersion.Document --output json)" \
  --action-names ec2:CreateVpc --context-entries \
  ContextKeyName=aws:RequestedRegion,ContextKeyValues=us-east-1,ContextKeyType=string \
  --query "EvaluationResults[].EvalDecision" --output text
```

O resultado `explicitDeny` mostra que a criação de uma VPC em `us-east-1` seria negada. Com `ContextKeyValues=sa-east-1`, o resultado é `implicitDeny`: o guarda-corpo não nega, e quem libera ou não é a permissão do grupo.
