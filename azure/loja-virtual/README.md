# Loja virtual: landing zone de aplicação na Azure

Primeira landing zone de aplicação da demonstração: a loja fictícia **Arquitetando Utilidades**, de utilidades de alumínio, em Python, num AKS dentro do spoke dedicado `loja-virtual`, com PostgreSQL gerenciado. Marca, produtos, preços e ilustrações são inventados; nenhum texto ou imagem vem de loja real.

O ambiente é provisionado usando um comando no Azure Cloud Shell para subir a aplicação integrados à landing zone de plataforma já implantada.

## Fluxo de informações

![Fluxo de informações da loja na Azure](docs/fluxo-da-loja.gif)

## Arquitetura da demonstração

![Arquitetura da demonstração na Azure, fase 1](docs/arquitetura-da-demo.gif)

O que o `implantar.sh` cria de fato: sem VPN, firewall central nem WAF, que só aparecem na [arquitetura de referência](../plataforma/README.md#visão-geral).

## O que é criado

| Peça | Recurso | Detalhe |
| --- | --- | --- |
| Landing zone de aplicação | `rg-arquitetandoanuvem-loja-virtual-brs` | Tags obrigatórias e `LandingZone = loja-virtual` |
| Spoke | `vnet-arquitetandoanuvem-loja-virtual-brs` (10.2.0.0/16) | `snet-aks` 10.2.0.0/22 e `snet-dados` 10.2.4.0/24, peering com o hub nos dois sentidos |
| Cluster | `aks-arquitetandoanuvem-loja-virtual-brs` | Plano de controle gerenciado (o "master") e 2 nós `Standard_B2ms` (2 vCPU e 8 GB, o menor tamanho em que o Istio gerenciado coube); identidades gerenciadas próprias para o cluster e para o kubelet; API só com credenciais do Entra ID (Azure RBAC, sem contas locais); Azure CNI Overlay com Cilium só como rede e network policy |
| Gateway | Gateway API do AKS (app routing com Istio) | `Gateway` com load balancer da Azure, HTTPS na porta 443, redirecionamento da porta 80 e `HTTPRoute` balanceando entre as réplicas |
| Endereço | `loja-arqnuvem-<sufixo>.brazilsouth.cloudapp.azure.com` | Nome DNS da própria Azure no IP público do gateway |
| Aplicação | Deployment `loja` | HPA de 2 a 4 réplicas, por CPU (70%) e memória (80%) |
| Imagem | `acrarqnuvemloja<sufixo>` (ACR Basic) | Construída com `az acr build`, sem Docker no Cloud Shell |
| Banco | `psql-arquitetandoanuvem-loja-brs` | PostgreSQL 16 Burstable `B1ms`, sem réplica; a aplicação usa o private endpoint em `snet-dados` |
| Segredos | `kv-arqnuvem-loja-<sufixo>` | Key Vault com RBAC e private endpoint: senha do banco (`senha-banco`), contas de demonstração (`contas-demo`) e certificado HTTPS (`loja-tls`) |
| Identidade da aplicação | `id-arquitetandoanuvem-loja-virtual-app-brs` | Identidade gerenciada federada com a service account `loja` (Workload Identity); só lê segredos do Key Vault |
| Logs | `log-arquitetandoanuvem-seguranca-brs`, no RG de segurança | Auditoria do AKS, logs dos contêineres, logs do PostgreSQL e auditoria do Key Vault |

## Segurança

Só dois IPs alcançam a loja, a API do cluster, o banco e o Key Vault: o do Cloud Shell, descoberto na hora com `curl -4 -s ifconfig.me`, e um IP extra opcional, na variável `ip_liberado`.

| Ponto de entrada | Como fica fechado |
| --- | --- |
| API do Kubernetes | `authorized_ip_ranges` do AKS só com os dois IPs, login só com credenciais do Entra ID (contas locais desligadas) e permissões por Azure RBAC |
| IP público do gateway | `loadBalancerSourceRanges` no serviço do gateway e, como segunda barreira, regra no NSG de `snet-aks` que só aceita as portas 80 e 443 dos dois IPs. O serviço usa `externalTrafficPolicy: Local`, que preserva o IP do cliente. O NSG libera as sondas do load balancer (`AzureLoadBalancer`) antes da regra que nega a internet: sem isso o load balancer marca os nós como fora do ar e a loja não responde de fora |
| Tráfego do cliente | HTTPS terminado no gateway; quem chega pela porta 80 recebe um redirecionamento 301 para o HTTPS |
| PostgreSQL | Firewall só com os dois IPs, para administração; a aplicação usa o private endpoint |
| Key Vault | Rede pública negada por padrão, liberada só para os dois IPs; os pods chegam pelo private endpoint; acesso por RBAC |
| Senha do banco | Fica só no Key Vault. A loja e o Job de carga a leem na hora de subir, com a Workload Identity: o token da service account `loja` é trocado no Entra ID pela identidade gerenciada da aplicação, sem segredo nenhum no cluster |
| Tráfego entre pods | Network policies aplicadas pelo Cilium: o namespace nega toda entrada por padrão, a loja só recebe do gateway e só sai para o DNS, o banco e o HTTPS (Entra ID e Key Vault) |
| Senhas dos clientes | Argon2id com os parâmetros mínimos da OWASP (19 MiB, 2 iterações) e salt aleatório por senha |
| Sessão | Cookie assinado, `Secure`, `HttpOnly` e `SameSite=Lax`, token CSRF em todo formulário e cabeçalhos CSP, `nosniff` e `X-Frame-Options` |
| Imagem | Construída em dois estágios: as dependências são instaladas num estágio separado e só o ambiente pronto vai para a imagem final, que não tem `pip`, roda com o usuário numérico 10001 e esconde o cabeçalho `Server` do uvicorn. No cluster, a imagem é referenciada pelo digest, não pela tag |
| Pods | Namespace `loja` com Pod Security `restricted` imposto: sem root, sem escalada de privilégio, sem capabilities, seccomp `RuntimeDefault`, sistema de arquivos só leitura, sem token da service account montado, sem variáveis de service links, limites de CPU, memória e disco, e PodDisruptionBudget |
| Gateway | Fica no namespace próprio `loja-gateway` (Pod Security `baseline`, porque os pods do Istio são gerenciados pela Azure) e só aceita rotas vindas do namespace `loja` |

O IP do Cloud Shell muda a cada sessão. Quando mudar, rode o `implantar.sh` de novo: ele descobre o IP atual e atualiza todas as regras.

A loja responde em HTTPS no nome `loja-arqnuvem-<sufixo>.brazilsouth.cloudapp.azure.com`, que a Azure dá ao IP público do gateway. Sem domínio próprio, o certificado é autoassinado pelo Key Vault, que o renova sozinho 30 dias antes de vencer; o navegador mostra um aviso de certificado, e isso é esperado. Um certificado reconhecido pelos navegadores, como o do Let's Encrypt, pede um domínio próprio, porque a validação não alcança um gateway fechado para dois IPs.

## Antes de começar

- A landing zone de plataforma precisa estar aplicada pelo Terraform (`azure/plataforma/terraform`), com o workspace de logs. O script confere isso.
- É preciso ser Owner da assinatura, porque o Terraform cria atribuições de papel: AcrPull para o kubelet, Key Vault Sszecrets User para a aplicação e, para você, Key Vault Secrets Officer, Key Vault Certificates Officer e Azure Kubernetes Service RBAC Cluster Admin.
- Para dar acesso de administrador do cluster a um grupo, como o `grp-arquitetandoanuvem-plataforma`, informe o object ID dele na variável `grupos_admin_cluster`.
- Para liberar um IP além do Cloud Shell, copie `terraform/terraform.tfvars.exemplo` para `terraform/terraform.tfvars` e troque o IP, ou exporte `IP_LIBERADO` antes de rodar.

## Implantar

```bash
cd deploy-producao/azure/loja-virtual
bash implantar.sh
```

O script roda tudo sem pedir nada:

1. Descobre o IP do Cloud Shell e confere o workspace da plataforma.
2. Roda os testes da aplicação (`pytest`) e, no Terraform, `init`, `fmt -check`, `validate` e `terraform test`. Qualquer falha para tudo antes de criar algo.
3. Aplica o Terraform: RG, spoke, peering, AKS, Gateway API, ACR, PostgreSQL, private endpoint, Key Vault com o certificado HTTPS, regras de IP e logs.
4. Constrói a imagem com `az acr build`.
5. Entra no cluster com a sua credencial do Entra ID (`kubelogin`), lê o certificado no Key Vault, cria os segredos do cluster, sem a senha do banco, e aplica os manifestos.
6. Roda o Job que popula a base: cerca de 60 produtos, 1.000 clientes da API aberta [randomuser.me](https://randomuser.me) com senhas aleatórias guardadas só como hash, e 2.000 pedidos. Se a API estiver fora do ar, usa um gerador local.
7. Espera a aplicação e o gateway, confere o HTTPS e o redirecionamento do HTTP e mostra o endereço da loja e as 3 contas de demonstração.

A primeira execução leva cerca de 20 minutos, a maior parte no AKS e no PostgreSQL.

## Testes

| Camada | Onde | O que garante |
| --- | --- | --- |
| Infraestrutura | `terraform/tests/loja.tftest.hcl`, com provider simulado | Nomes e tags; spoke e sub-redes; peering com o hub; AKS com 2 nós B2ms, Cilium, os IPs autorizados, identidades gerenciadas e API só com Entra ID; Workload Identity da aplicação com leitura de segredos e private endpoint do Key Vault; Gateway API gerenciado; NSG só com os dois IPs; PostgreSQL B1ms com firewall só dos dois IPs e private endpoint; Key Vault com RBAC e rede fechada; certificado HTTPS autoassinado no Key Vault, em PEM e com chave de 2048 bits; NSG com as portas 80 e 443; logs indo para o RG de segurança; e bloqueio de IP inválido, de `0.0.0.0` e de spoke sobreposto ao hub |
| Aplicação | `app/tests`, com SQLite em memória | Argon2id com salt diferente para a mesma senha; catálogo e carrinho sem login; finalizar compra exigindo login; pedido gravado após o login; CSRF; cookie (com `Secure` atrás do HTTPS) e cabeçalhos de segurança; redirecionamento externo ignorado; carga idempotente e com fallback; senha do banco lida no Key Vault com a credencial da Workload Identity |
| Contêineres | `app/tests/test_conteineres.py`, lendo o Dockerfile e os manifestos | Imagem em dois estágios, sem `pip` e com usuário numérico; namespace `restricted`; cada pod sem root, sem escalada, sem capabilities, só leitura, sem token montado, com limites de CPU, memória e disco; gateway em namespace próprio; PDB; nenhum RoleBinding para a service account |

Para rodar só os testes:

```bash
cd terraform && terraform init && terraform test && cd ..
python3 -m venv ~/.venv-loja-virtual && ~/.venv-loja-virtual/bin/pip install -r app/requirements-dev.txt
cd app && ~/.venv-loja-virtual/bin/python -m pytest -q
```

## Ver o HPA funcionando

```bash
bash gerar-carga.sh 180
```

Três pods, também dentro das regras do Pod Security `restricted`, disparam requisições contra o serviço interno da loja por 3 minutos, e o `kubectl get hpa -w` mostra as réplicas subindo até 4. Ao sair, os geradores são removidos e, alguns minutos depois, a loja volta a 2 réplicas.

## Ver os logs no RG de segurança

No portal, abra o workspace `log-arquitetandoanuvem-seguranca-brs` > Logs:

```kusto
AKSAuditAdmin | take 20
ContainerLogV2 | where PodNamespace == "loja" | take 20
AzureDiagnostics | where ResourceProvider == "MICROSOFT.DBFORPOSTGRESQL" | take 20
AzureDiagnostics | where ResourceProvider == "MICROSOFT.KEYVAULT" | take 20
```

Os logs começam a aparecer alguns minutos depois da implantação.

## Custo

Com tudo ligado, cerca de US$ 0,35 por hora (2 nós B2ms, PostgreSQL B1ms, load balancer, IP público, private endpoint, ACR Basic e Key Vault, incluindo o certificado), mais a ingestão de logs, limitada a 1 GB por dia. É uma estimativa; confira na [calculadora da Azure](https://azure.microsoft.com/pricing/calculator/) para Brazil South.

## Destruir

```bash
bash destruir.sh
```

Remove a loja inteira e mantém a plataforma. O Key Vault é apagado de vez (sem ficar em soft delete), para não prender o nome.

## Pontos de atenção

- O tamanho dos nós começou em `Standard_B2s` (4 GB), mas o istiod do gateway gerenciado ficou `Pending` por falta de recursos. O padrão passou a ser `Standard_B2ms` (8 GB). Para tentar outro tamanho, mude `tamanho_no` no `terraform.tfvars`.
- O `az acr build` usa o ACR Tasks, que a Microsoft bloqueia em assinaturas de avaliação gratuita. Nesse caso, use uma assinatura paga (pay-as-you-go).
- O ACR Basic não aceita regra de rede: o registro exige login, mas não fica restrito aos dois IPs. Restringir pede o nível Premium.
- A aplicação usa o administrador do banco, com a senha lida no Key Vault. O próximo passo é o login no PostgreSQL pelo Entra ID, com a mesma identidade da aplicação, sem senha nenhuma.
- O IP do Cloud Shell muda a cada sessão; enquanto o script não rodar de novo, o IP novo não alcança nada.
