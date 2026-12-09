# Landing zone de plataforma na Azure

Primeiro passo da demonstração: a landing zone de plataforma recomendada pelo [Cloud Adoption Framework](https://learn.microsoft.com/pt-br/azure/cloud-adoption-framework/ready/landing-zone/design-area/resource-org-subscriptions), em uma única assinatura. O CAF recomenda uma assinatura para cada área da plataforma; por questões didáticas, cada área foi representada usando um resource group.

A mesma landing zone pode ser implementada em Terraform ou Bicep. Use uma ou outra, nunca as duas ao mesmo tempo, porque criam os mesmos nomes.

## Visão geral

![Versão completa da Landing zones Azure com a loja virtual e o on-premises via VPN](docs/landing-zones-azure.gif)

O diagrama da versão completa mostra como o ambiente ficaria próximo de um cenário real: o on-premises ligado por VPN site-to-site ao hub, o Azure Firewall inspecionando o tráfego híbrido, um Application Gateway com WAF na frente do AKS e a migração de um PostgreSQL local para o Flexible Server. 

![Versão simplificada da Landing zones Azure com a loja virtual](docs/demo-azure-fase1.gif)
O código deste repositório é uma versão simplificada da arquitetura, usada para fins didáticos.


![Deploy via GitHub Actions com WIF, Checkov e OPA](docs/deploy-github-actions.gif)

Este diagrama mostra o deploy de referência em um ambiente de produção: GitHub Actions sem segredos, trocando tokens OIDC por identidades gerenciadas (Workload Identity Federation), Checkov no código, OPA no plano do Terraform, aprovação no environment de produção e Azure Policy como última barreira.

O deploy na demonstração é feito por meio de um script chamada implantar.sh. Ele simula as etapas de execução um pipeline (init, fmt, validate, test, plan, apply).

## O que é criado

| Área | Resource group | O que vai abrigar nos próximos passos |
| --- | --- | --- |
| Gerenciamento | `rg-arquitetandoanuvem-gerenciamento-brs` | Alertas, orçamentos e automação da plataforma |
| Segurança | `rg-arquitetandoanuvem-seguranca-brs` | Arquivo de logs, como a conta Log Archive da AWS: Log Analytics com o Activity Log e cópia imutável para auditoria |
| Identidade | `rg-arquitetandoanuvem-identidade-brs` | Ferramentas de gerenciamento de identidades |
| Conectividade | `rg-arquitetandoanuvem-conectividade-brs` | Rede hub, DNS e conectividade híbrida |

O RG de conectividade recebe a rede hub-spoke e o RG de segurança recebe o arquivo de logs; gerenciamento e identidade ficam vazios por enquanto. Cada RG tem as tags `LandingZone`, `CentroCusto`, `Ambiente`, `GerenciadoPor`, `Area` e `Finalidade`.

Restrições, atribuídas na assinatura com policies nativas da Azure:

| Atribuição | Efeito |
| --- | --- |
| `arquitetandoanuvem-regioes-permitidas` | Nega recursos fora de `brazilsouth` (recursos globais continuam permitidos) |
| `arquitetandoanuvem-regioes-permitidas-rg` | Nega resource groups fora de `brazilsouth` |
| `arquitetandoanuvem-tag-landingzone` | Nega resource group sem a tag `LandingZone` |
| `arquitetandoanuvem-tag-centrocusto` | Nega resource group sem a tag `CentroCusto` |
| `arquitetandoanuvem-tag-ambiente` | Nega resource group sem a tag `Ambiente` |

Rede hub-spoke, no RG de conectividade:

| Recurso | Nome | Faixa |
| --- | --- | --- |
| VNet do hub | `vnet-arquitetandoanuvem-hub-brs` | 10.0.0.0/16 |
| Sub-rede reservada para o Azure Firewall | `AzureFirewallSubnet` | 10.0.0.0/26 |
| Sub-rede reservada para o VPN/ExpressRoute | `GatewaySubnet` | 10.0.0.64/27 |
| Sub-rede de serviços compartilhados | `snet-compartilhada` | 10.0.1.0/24 |
| VNet spoke | `vnet-arquitetandoanuvem-spoke-brs` | 10.1.0.0/16 |
| Sub-rede de aplicação | `snet-app` | 10.1.1.0/24 |
| Sub-rede de dados | `snet-dados` | 10.1.2.0/24 |
| NSGs | `nsg-arquitetandoanuvem-{compartilhada,app,dados}-brs` | Um por sub-rede comum, com a regra `nega-entrada-internet` |
| Peering | `peer-hub-para-spoke` e `peer-spoke-para-hub` | Nos dois sentidos, com tráfego encaminhado permitido, para um firewall futuro no hub |

As sub-redes de firewall e gateway ficam vazias, só com a faixa reservada: os nomes são exigidos pela Azure e elas não aceitam NSG. As faixas mudam nas variáveis `faixa_hub` e `faixa_spoke` (Terraform) ou `faixaHub` e `faixaSpoke` (Bicep), que precisam ser blocos /16 sem sobreposição.

Arquivo de logs, no RG de segurança:

| Recurso | Nome | Detalhe |
| --- | --- | --- |
| Log Analytics | `log-arquitetandoanuvem-seguranca-brs` | Retenção de 30 dias e limite de 1 GB por dia (variável `cota_diaria_logs_gb`, ou `cotaDiariaLogsGb` no Bicep) |
| Activity Log da assinatura | `arquitetandoanuvem-activity-log` | Categorias Administrative, Security e Policy enviadas ao workspace |

As landing zones de aplicação, como a [loja virtual](../loja-virtual/README.md), mandam para esse workspace a auditoria do AKS, os logs dos contêineres e os do banco.

Custo: próximo a zero. Resource groups, policies, VNets, sub-redes e NSGs não são cobrados. O peering cobra por GB que passa entre as VNets, e sem tráfego não há cobrança. O Log Analytics cobra por GB ingerido; só com o Activity Log são centavos por mês, e o limite diário de 1 GB segura os gastos quando a loja estiver no ar.

## Grupos do Entra ID

O script `comum/criar-grupos.sh` cria os grupos das três equipes principais, se ainda não existirem:

| Grupo | Equipe |
| --- | --- |
| `grp-arquitetandoanuvem-plataforma` | Plataforma: gerenciamento, identidade e conectividade |
| `grp-arquitetandoanuvem-seguranca` | Segurança: arquivo de logs e conformidade |
| `grp-arquitetandoanuvem-redes` | Redes: hub, spokes, NSGs e peerings |

Em um ambiente de produção os papéis são segregados, com cada equipe acessando apenas os recursos relevantes para as suas atividades. Os grupos servem para demonstrar esse conceito. 

```bash
bash comum/criar-grupos.sh
```

É preciso ter permissão para criar grupos no Entra ID (por padrão, qualquer usuário membro do tenant pode, a menos que o administrador tenha bloqueado). Para criar um grupo avulso, o comando é:

```bash
az ad group create --display-name grp-arquitetandoanuvem-redes --mail-nickname grp-arquitetandoanuvem-redes --description "Equipe de redes"
```

Para remover os três: `bash comum/criar-grupos.sh --remover`. Os papéis de cada grupo nos RGs entram num passo seguinte.

## Antes de começar

- Abra o Cloud Shell em Bash no portal da Azure. Ele já tem `az`, Terraform e Bicep.
- É preciso ser Owner da assinatura, ou Contributor com Resource Policy Contributor.
- Confira a assinatura ativa e troque se precisar:

```bash
az account show --query "{assinatura:name, usuario:user.name}" -o table
az account set --subscription "<nome da assinatura>"
```

- Envie o zip do repositório para o Cloud Shell (botão "Gerenciar arquivos" > "Carregar") e descompacte:

```bash
unzip deploy-producao.zip && cd deploy-producaos/azure/plataforma
```

## Opção 1: Terraform

```bash
cd terraform
bash implantar.sh
```

O script roda, nesta ordem, `init`, `fmt -check`, `validate`, `terraform test` e `plan`, e pede confirmação antes do `apply`. Se qualquer etapa falhar, ele para e nada é implantado.

O `plan` mostra 26 recursos a criar: 4 resource groups, 5 atribuições de policy, 2 VNets, 5 sub-redes, 3 NSGs, 3 associações de NSG, 2 peerings, o workspace de logs e o envio do Activity Log. O estado fica em `terraform.tfstate`, nesta pasta. Não apague esse arquivo enquanto a landing zone existir, porque é por ele que o Terraform sabe o que criou.

Para mudar os valores padrão, copie `terraform.tfvars.exemplo` para `terraform.tfvars` e edite.

Para destruir:

```bash
bash destruir.sh
```

Ele pede `sim` e recusa se a loja virtual ainda existir, porque ela usa o hub e o workspace de logs.

### Testes

Os testes ficam em `terraform/tests/plataforma.tftest.hcl` e usam um provider simulado: não criam nada na Azure e não precisam de credenciais. Para rodar só os testes:

```bash
cd terraform
terraform init
terraform test
```

| Teste | Objetivo |
| --- | --- |
| `cria_as_quatro_areas_do_caf` | Os quatro RGs (gerenciamento, segurança, identidade, conectividade), com o padrão de nome e em `brazilsouth` |
| `resource_groups_tem_as_tags_obrigatorias` | Todo RG tem as tags obrigatórias preenchidas, `LandingZone = plataforma`, `Area` e `GerenciadoPor` |
| `policies_restringem_regiao_e_exigem_tags` | As policies nativas certas, só `brazilsouth` permitida, uma policy por tag obrigatória, atribuídas na assinatura |
| `bloqueia_regiao_fora_da_lista` | Um RG fora das regiões permitidas barra o plano |
| `bloqueia_tag_obrigatoria_que_os_resource_groups_nao_tem` | Exigir uma tag que os RGs não têm barra o plano, porque a policy negaria os próprios RGs |
| `bloqueia_prefixo_fora_do_padrao` | Prefixo com maiúsculas ou fora de 2 a 20 caracteres é recusado |
| `bloqueia_lista_de_regioes_vazia` | A lista de regiões permitidas não pode ser vazia |
| `bloqueia_centro_de_custo_vazio` e `bloqueia_ambiente_vazio` | As tags `CentroCusto` e `Ambiente` não podem ficar vazias |
| `rede_hub_spoke_no_rg_de_conectividade` | Hub e spoke no RG de conectividade, com nomes, faixas e sub-redes esperados; NSG só nas sub-redes comuns, todos negando entrada da internet; peering nos dois sentidos |
| `bloqueia_faixas_sobrepostas` | Hub e spoke com a mesma faixa barram o plano |
| `bloqueia_faixa_que_nao_e_16` | Faixa que não é /16 é recusada |
| `arquivo_de_logs_no_rg_de_seguranca` | Workspace com o nome certo, no RG de segurança, com 30 dias de retenção e limite de 1 GB por dia; Activity Log da assinatura enviado a ele com Administrative, Security e Policy |
| `bloqueia_cota_de_logs_zerada` | O limite diário de logs precisa ser de pelo menos 1 GB |

As mesmas regras valem fora dos testes: um `terraform plan` com valores errados falha com a mensagem da validação, antes de chegar à Azure.

## Opção 2: Bicep

O Bicep não guarda estado em arquivo. Aqui ele é implantado como deployment stack, que registra na própria Azure o que foi criado e permite destruir tudo com um comando.

```bash
cd bicep
bash implantar.sh
```

O script roda, nesta ordem, a compilação com o linter, o `az deployment sub validate`, os testes e o `what-if`, e pede confirmação antes de criar o stack. Se qualquer etapa falhar, ele para e nada é implantado. O `what-if` faz o papel do `terraform plan`. Para mudar os valores, edite `main.bicepparam`.

Para destruir:

```bash
bash destruir.sh
```

Ele pede `sim`, recusa se a loja virtual ainda existir e apaga o deployment stack com tudo o que ele criou (`az stack sub delete --action-on-unmanage deleteAll`).

### Testes

O Bicep não tem um framework de testes estável como o `terraform test`. Os testes ficam em `bicep/tests/testar.sh` e usam a própria Azure, sem criar nada: precisam do login do Cloud Shell. Para rodar só os testes:

```bash
cd bicep
bash tests/testar.sh
```

| Grupo | Como funciona | O que garante |
| --- | --- | --- |
| O que precisa existir | O `what-if` devolve, em JSON, os recursos já resolvidos, e o `jq` confere cada regra | Os quatro RGs do CAF com o padrão de nome e em `brazilsouth`; tags obrigatórias preenchidas, `LandingZone = plataforma`, `Area` e `GerenciadoPor = bicep`; as policies nativas certas, só `brazilsouth` permitida e uma policy por tag obrigatória; a rede hub-spoke no RG de conectividade, com as mesmas regras do teste de rede do Terraform; o workspace de logs no RG de segurança e o Activity Log enviado a ele |
| O que precisa ser barrado | O `az deployment sub validate` roda com um valor errado de cada vez e precisa falhar pelo motivo certo | Região fora da lista, tag obrigatória que os RGs não têm, prefixo com maiúsculas ou longo demais, lista de regiões vazia, `CentroCusto` ou `Ambiente` vazios, faixas sobrepostas ou que não são /16 |

As regras que barram valores errados ficam no `main.bicep`, nos decoradores dos parâmetros e na função `fail()`, com as mesmas mensagens do Terraform. Os testes esperam o prefixo `arquitetandoanuvem`; se mudar o prefixo no `main.bicepparam`, mude também a variável `PREFIXO` no início de `tests/testar.sh`.

## Conferir o resultado

```bash
az group list --query "[?tags.LandingZone=='plataforma'].{nome:name, area:tags.Area, gerenciadoPor:tags.GerenciadoPor}" -o table
az policy assignment list --query "[?starts_with(name,'arquitetandoanuvem')].{nome:name, exibicao:displayName}" -o table
az network vnet list -g rg-arquitetandoanuvem-conectividade-brs --query "[].{vnet:name, faixa:addressSpace.addressPrefixes[0], subRedes:length(subnets)}" -o table
az network vnet peering list -g rg-arquitetandoanuvem-conectividade-brs --vnet-name vnet-arquitetandoanuvem-hub-brs --query "[].{peering:name, estado:peeringState}" -o table
```

No portal: Resource groups, filtro pela tag `LandingZone = plataforma`; e Policy > Atribuições.

## Ver as restrições funcionando

As policies podem levar alguns minutos para valer depois da criação.

```bash
az group create -n rg-teste-eua -l eastus --tags LandingZone=teste CentroCusto=teste Ambiente=demo
az group create -n rg-teste-sem-tag -l brazilsouth
az group create -n rg-teste-ok -l brazilsouth --tags LandingZone=teste CentroCusto=teste Ambiente=demo
az group delete -n rg-teste-ok --yes
```

Os dois primeiros comandos devem falhar com `RequestDisallowedByPolicy`, um pela região e outro pelas tags. O terceiro cria o resource group, que o quarto apaga.

## Pontos de atenção

- As policies valem para a assinatura inteira, não só para a landing zone. Qualquer resource group novo sem as três tags, ou fora de `brazilsouth`, é negado. Isso inclui os que a própria Azure cria sozinha, como o `NetworkWatcherRG`. Use uma assinatura só para a demonstração.
- Ao criar a primeira VNet da região, a Azure tenta criar sozinha o resource group `NetworkWatcherRG`, sem tags. A policy de tags nega essa criação; a rede funciona normalmente, só fica sem o Network Watcher automático. Se a assinatura já tiver o `NetworkWatcherRG`, nada muda.
- Resource groups que já existiam não são apagados nem alterados. Eles aparecem como não conformes em Policy > Conformidade, e uma alteração neles que não inclua as tags passa a ser negada.
- Para pausar as restrições sem destruir nada, troque o modo de imposição das atribuições para "Desabilitado" no portal.
