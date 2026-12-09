data "aws_caller_identity" "atual" {}

data "aws_iam_session_context" "atual" {
  arn = data.aws_caller_identity.atual.arn
}

data "aws_vpc" "hub" {
  tags = {
    Name = "vpc-${var.prefixo}-hub-${var.regiao_abreviada}"
  }
}

data "aws_route_table" "hub" {
  vpc_id = data.aws_vpc.hub.id

  tags = {
    Name = "rt-${var.prefixo}-hub-${var.regiao_abreviada}"
  }
}

locals {
  nome_cluster = "eks-${var.prefixo}-loja"
  nome_banco   = "aurora-${var.prefixo}-loja"

  ips_liberados   = compact([var.ip_cloud_shell, var.ip_liberado])
  cidrs_liberados = [for ip in local.ips_liberados : "${ip}/32"]

  zonas = var.zonas

  kms_logs_contexto = "arn:aws:logs:${var.regiao}:${data.aws_caller_identity.atual.account_id}:log-group:*"

  sub_redes = {
    publica = { for i, zona in local.zonas : zona => cidrsubnet(var.faixa_spoke, 8, i) }
    privada = { for i, zona in local.zonas : zona => cidrsubnet(var.faixa_spoke, 6, i + 1) }
    dados   = { for i, zona in local.zonas : zona => cidrsubnet(var.faixa_spoke, 8, i + 20) }
  }

  administradores = toset(concat([data.aws_iam_session_context.atual.issuer_arn], var.administradores_cluster))

  tags = {
    LandingZone   = "loja-virtual"
    CentroCusto   = var.centro_custo
    Ambiente      = var.ambiente
    GerenciadoPor = "terraform"
  }

  tags_logs = merge(local.tags, {
    LandingZone = "plataforma"
    Area        = "seguranca"
    Origem      = "loja-virtual"
  })
}

resource "aws_resourcegroups_group" "loja" {
  name        = "rg-${var.prefixo}-loja-virtual-${var.regiao_abreviada}"
  description = "Recursos da loja virtual de exemplo"

  resource_query {
    query = jsonencode({
      ResourceTypeFilters = ["AWS::AllSupported"]
      TagFilters = [
        { Key = "LandingZone", Values = ["loja-virtual"] },
      ]
    })
  }

  tags = local.tags
}
