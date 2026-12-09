locals {
  areas = {
    gerenciamento = "Alertas orcamentos e automacao da plataforma"
    seguranca     = "Arquivo de logs e auditoria"
    identidade    = "Ferramentas de gerenciamento de identidades"
    conectividade = "Rede hub DNS e conectividade hibrida"
  }

  tags_padrao = {
    LandingZone   = "plataforma"
    CentroCusto   = var.centro_custo
    Ambiente      = var.ambiente
    GerenciadoPor = "terraform"
  }

  servicos_globais = [
    "a4b:*", "acm:*", "aws-marketplace-management:*", "aws-marketplace:*", "aws-portal:*",
    "budgets:*", "ce:*", "chime:*", "cloudfront:*", "config:*", "cur:*", "directconnect:*",
    "ec2:DescribeRegions", "ec2:DescribeTransitGateways", "ec2:DescribeVpnGateways",
    "fms:*", "globalaccelerator:*", "health:*", "iam:*", "importexport:*", "kms:*",
    "mobileanalytics:*", "networkmanager:*", "organizations:*", "pricing:*",
    "route53:*", "route53domains:*", "route53-recovery-cluster:*",
    "route53-recovery-control-config:*", "route53-recovery-readiness:*",
    "s3:GetAccountPublic*", "s3:ListAllMyBuckets", "s3:ListMultiRegionAccessPoints",
    "s3:PutAccountPublic*", "shield:*", "sts:*", "support:*", "trustedadvisor:*",
    "waf-regional:*", "waf:*", "wafv2:*", "wellarchitected:*",
  ]

  acoes_que_criam_recursos = {
    CriarVpc = {
      acao    = "ec2:CreateVpc"
      recurso = "arn:aws:ec2:*:*:vpc/*"
    }
    CriarSubRede = {
      acao    = "ec2:CreateSubnet"
      recurso = "arn:aws:ec2:*:*:subnet/*"
    }
    CriarSecurityGroup = {
      acao    = "ec2:CreateSecurityGroup"
      recurso = "arn:aws:ec2:*:*:security-group/*"
    }
    CriarResourceGroup = {
      acao    = "resource-groups:CreateGroup"
      recurso = "arn:aws:resource-groups:*:*:group/*"
    }
  }

  regras_de_tag = flatten([
    for tag in var.tags_obrigatorias : [
      for nome, a in local.acoes_que_criam_recursos : {
        Sid       = "ExigeTag${tag}Ao${nome}"
        Effect    = "Deny"
        Action    = a.acao
        Resource  = a.recurso
        Condition = { Null = { "aws:RequestTag/${tag}" = "true" } }
      }
    ]
  ])
}

resource "aws_resourcegroups_group" "area" {
  for_each = local.areas

  name        = "rg-${var.prefixo}-${each.key}-${var.regiao_abreviada}"
  description = each.value

  resource_query {
    query = jsonencode({
      ResourceTypeFilters = ["AWS::AllSupported"]
      TagFilters = [
        { Key = "LandingZone", Values = ["plataforma"] },
        { Key = "Area", Values = [each.key] },
      ]
    })
  }

  tags = merge(local.tags_padrao, {
    Area       = each.key
    Finalidade = each.value
  })

  lifecycle {
    precondition {
      condition     = contains(var.regioes_permitidas, var.regiao)
      error_message = "Os recursos somente podem ser criados em regioes permitidas."
    }

    precondition {
      condition     = alltrue([for tag in var.tags_obrigatorias : contains(keys(local.tags_padrao), tag)])
      error_message = "Toda tag obrigatoria precisa estar nas tags padrao, senao o guarda-corpo negaria os proprios recursos."
    }
  }
}

resource "aws_iam_policy" "regioes_permitidas" {
  name        = "${var.prefixo}-regioes-permitidas"
  description = "Nega acoes fora das regioes permitidas, exceto servicos globais."

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "NegaForaDasRegioesPermitidas"
      Effect    = "Deny"
      NotAction = local.servicos_globais
      Resource  = "*"
      Condition = {
        StringNotEquals = { "aws:RequestedRegion" = var.regioes_permitidas }
      }
    }]
  })

  tags = merge(local.tags_padrao, { Area = "seguranca" })
}

resource "aws_iam_policy" "tags_obrigatorias" {
  name        = "${var.prefixo}-tags-obrigatorias"
  description = "Nega a criacao de VPCs, sub-redes, security groups e resource groups sem as tags obrigatorias."

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = local.regras_de_tag
  })

  tags = merge(local.tags_padrao, { Area = "seguranca" })
}
