locals {
  tags_rede = merge(local.tags_padrao, {
    Area = "conectividade"
  })

  sub_redes_hub = {
    firewall      = cidrsubnet(var.faixa_hub, 10, 0)
    transit       = cidrsubnet(var.faixa_hub, 11, 2)
    compartilhada = cidrsubnet(var.faixa_hub, 8, 1)
  }

  sub_redes_spoke = {
    app   = cidrsubnet(var.faixa_spoke, 8, 1)
    dados = cidrsubnet(var.faixa_spoke, 8, 2)
  }
}

resource "aws_vpc" "hub" {
  cidr_block           = var.faixa_hub
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.tags_rede, {
    Name = "vpc-${var.prefixo}-hub-${var.regiao_abreviada}"
  })

  lifecycle {
    precondition {
      condition     = cidrsubnet(var.faixa_hub, 0, 0) != cidrsubnet(var.faixa_spoke, 0, 0)
      error_message = "As faixas do hub e do spoke nao podem se sobrepor."
    }

    precondition {
      condition     = startswith(var.zona, var.regiao)
      error_message = "A zona de disponibilidade precisa ser da regiao escolhida."
    }
  }
}

resource "aws_vpc" "spoke" {
  cidr_block           = var.faixa_spoke
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.tags_rede, {
    Name = "vpc-${var.prefixo}-spoke-${var.regiao_abreviada}"
  })
}

resource "aws_subnet" "hub" {
  for_each = local.sub_redes_hub

  vpc_id            = aws_vpc.hub.id
  cidr_block        = each.value
  availability_zone = var.zona

  tags = merge(local.tags_rede, {
    Name = "snet-${var.prefixo}-${each.key}-${var.regiao_abreviada}"
  })
}

resource "aws_subnet" "spoke" {
  for_each = local.sub_redes_spoke

  vpc_id            = aws_vpc.spoke.id
  cidr_block        = each.value
  availability_zone = var.zona

  tags = merge(local.tags_rede, {
    Name = "snet-${var.prefixo}-${each.key}-${var.regiao_abreviada}"
  })
}

resource "aws_security_group" "hub" {
  name        = "secgrp-${var.prefixo}-compartilhada-${var.regiao_abreviada}"
  description = "Servicos compartilhados do hub: entrada so das redes internas"
  vpc_id      = aws_vpc.hub.id

  tags = merge(local.tags_rede, {
    Name = "secgrp-${var.prefixo}-compartilhada-${var.regiao_abreviada}"
  })
}

resource "aws_security_group" "spoke" {
  for_each = toset(["app", "dados"])

  name        = "secgrp-${var.prefixo}-${each.key}-${var.regiao_abreviada}"
  description = "Camada ${each.key} do spoke: entrada so das redes internas"
  vpc_id      = aws_vpc.spoke.id

  tags = merge(local.tags_rede, {
    Name = "secgrp-${var.prefixo}-${each.key}-${var.regiao_abreviada}"
  })
}

locals {
  security_groups = merge(
    { compartilhada = aws_security_group.hub.id },
    { for nome, sg in aws_security_group.spoke : nome => sg.id },
  )
}

resource "aws_vpc_security_group_ingress_rule" "redes_internas" {
  for_each = {
    for par in setproduct(keys(local.security_groups), ["hub", "spoke"]) :
    "${par[0]}-${par[1]}" => { sg = par[0], faixa = par[1] == "hub" ? var.faixa_hub : var.faixa_spoke }
  }

  security_group_id = local.security_groups[each.value.sg]
  cidr_ipv4         = each.value.faixa
  ip_protocol       = "-1"
  description       = "Entrada a partir da rede interna"

  tags = local.tags_rede
}

resource "aws_vpc_security_group_egress_rule" "saida" {
  for_each = local.security_groups

  security_group_id = each.value
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Saida liberada, como no padrao da AWS"

  tags = local.tags_rede
}

resource "aws_vpc_peering_connection" "hub_spoke" {
  vpc_id      = aws_vpc.hub.id
  peer_vpc_id = aws_vpc.spoke.id
  auto_accept = true

  tags = merge(local.tags_rede, {
    Name = "pcx-${var.prefixo}-hub-spoke-${var.regiao_abreviada}"
  })
}

resource "aws_route_table" "hub" {
  vpc_id = aws_vpc.hub.id

  route {
    cidr_block                = var.faixa_spoke
    vpc_peering_connection_id = aws_vpc_peering_connection.hub_spoke.id
  }

  tags = merge(local.tags_rede, {
    Name = "rt-${var.prefixo}-hub-${var.regiao_abreviada}"
  })
}

resource "aws_route_table" "spoke" {
  vpc_id = aws_vpc.spoke.id

  route {
    cidr_block                = var.faixa_hub
    vpc_peering_connection_id = aws_vpc_peering_connection.hub_spoke.id
  }

  tags = merge(local.tags_rede, {
    Name = "rt-${var.prefixo}-spoke-${var.regiao_abreviada}"
  })
}

resource "aws_route_table_association" "hub" {
  for_each = aws_subnet.hub

  subnet_id      = each.value.id
  route_table_id = aws_route_table.hub.id
}

resource "aws_route_table_association" "spoke" {
  for_each = aws_subnet.spoke

  subnet_id      = each.value.id
  route_table_id = aws_route_table.spoke.id
}
