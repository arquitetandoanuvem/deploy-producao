# Landing zone de plataforma: Azure e AWS

Demonstração didática do conceito de landing zone de plataforma a partir do cenário estudado. A versão completa da arquitetura está disponível na pasta docs. Ela possui mais componentes e gera um consumo maior de recursos, por essa razão o cenário implementado é uma versão simplificada.

Os exemplos utilizam os provedores Azure e AWS. Cada pasta é independente e os comandos devem ser executados no navegador, usando o cloud shell do provedor de nuvem selecionado.

Abaixo segue a descrição da estrutura das pastas e ferramentas usadas:

| Pasta | Nuvem | Ferramentas | Onde rodar |
| --- | --- | --- | --- |
| [`azure/plataforma/`](azure/plataforma/README.md) | Microsoft Azure, `brazilsouth` | Terraform e Bicep | Azure Cloud Shell |
| [`aws/plataforma/`](aws/plataforma/README.md) | AWS, `sa-east-1` | Terraform e CloudFormation | AWS CloudShell |

```text
lz-plataforma/
├── azure/
│   ├── plataforma/      landing zone de plataforma (terraform, bicep e scripts comuns)
│   └── loja-virtual/    landing zone de aplicação: a loja em AKS e PostgreSQL
└── aws/
    ├── plataforma/      landing zone de plataforma (terraform, cloudformation e scripts comuns)
    └── loja-virtual/    landing zone de aplicação: a mesma loja em EKS e Aurora
```

As duas implementações seguem o mesmo desenho:

| Peça | Azure | AWS |
| --- | --- | --- |
| Áreas da plataforma: gerenciamento, segurança, identidade e conectividade | Um resource group por área | Um AWS Resource Group por área, reunido por tags |
| Restrição de região | Azure Policy na assinatura | Policy IAM de guarda-corpo nos grupos das equipes |
| Tags obrigatórias (`LandingZone`, `CentroCusto`, `Ambiente`) | Azure Policy nos resource groups | Policy IAM na criação de VPCs, sub-redes, security groups e resource groups |
| Rede hub-spoke | VNets 10.0.0.0/16 e 10.1.0.0/16, NSGs e peering | VPCs 10.10.0.0/16 e 10.11.0.0/16, security groups, peering e rotas |
| Grupos das equipes (plataforma, segurança, redes) | Entra ID | IAM |
| Testes que barram o deploy | `terraform test` e testes com `what-if` e `validate` | `terraform test` e testes com change set |

Sobre cada plataforma roda a mesma landing zone de aplicação, a loja virtual: [na Azure](azure/loja-virtual/README.md), em AKS e PostgreSQL, e [na AWS](aws/loja-virtual/README.md), em EKS e Aurora, cada uma num spoke próprio e com a mesma imagem.

Todos os nomes usam o prefixo `arquitetandoanuvem`. O custo das duas plataformas é praticamente zero enquanto não houver tráfego entre as redes; as lojas virtuais custam por hora e devem ser destruídas ao fim de cada demonstração.
