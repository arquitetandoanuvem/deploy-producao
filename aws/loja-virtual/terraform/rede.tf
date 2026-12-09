resource "aws_vpc" "loja" {
  cidr_block           = var.faixa_spoke
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.tags, {
    Name = "vpc-${var.prefixo}-loja-virtual-${var.regiao_abreviada}"
  })

  lifecycle {
    precondition {
      condition = alltrue([
        for faixa in concat(var.faixas_ocupadas, [data.aws_vpc.hub.cidr_block]) :
        cidrsubnet(faixa, 0, 0) != cidrsubnet(var.faixa_spoke, 0, 0)
      ])
      error_message = "A faixa da loja nao pode repetir a do hub nem a de outro spoke."
    }
  }
}

resource "aws_flow_log" "loja" {
  vpc_id               = aws_vpc.loja.id
  traffic_type         = "REJECT"
  log_destination_type = "cloud-watch-logs"
  log_destination      = aws_cloudwatch_log_group.fluxo.arn
  iam_role_arn         = aws_iam_role.fluxo.arn

  tags = local.tags
}

resource "aws_iam_role" "fluxo" {
  name = "${var.prefixo}-loja-flow-logs"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy" "fluxo" {
  name = "grava-flow-logs"
  role = aws_iam_role.fluxo.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
      Resource = "${aws_cloudwatch_log_group.fluxo.arn}:*"
    }]
  })
}

resource "aws_default_security_group" "loja" {
  vpc_id = aws_vpc.loja.id

  tags = merge(local.tags, {
    Name = "secgrp-${var.prefixo}-loja-padrao-${var.regiao_abreviada}"
  })
}

resource "aws_internet_gateway" "loja" {
  vpc_id = aws_vpc.loja.id

  tags = merge(local.tags, {
    Name = "igw-${var.prefixo}-loja-virtual-${var.regiao_abreviada}"
  })
}

resource "aws_subnet" "publica" {
  for_each = local.sub_redes.publica

  vpc_id            = aws_vpc.loja.id
  cidr_block        = each.value
  availability_zone = each.key

  tags = merge(local.tags, {
    Name                     = "snet-${var.prefixo}-loja-publica-${each.key}"
    "kubernetes.io/role/elb" = "1"
  })
}

resource "aws_subnet" "privada" {
  for_each = local.sub_redes.privada

  vpc_id            = aws_vpc.loja.id
  cidr_block        = each.value
  availability_zone = each.key

  tags = merge(local.tags, {
    Name                              = "snet-${var.prefixo}-loja-privada-${each.key}"
    "kubernetes.io/role/internal-elb" = "1"
  })
}

resource "aws_subnet" "dados" {
  for_each = local.sub_redes.dados

  vpc_id            = aws_vpc.loja.id
  cidr_block        = each.value
  availability_zone = each.key

  tags = merge(local.tags, {
    Name = "snet-${var.prefixo}-loja-dados-${each.key}"
  })
}

resource "aws_eip" "nat" {
  domain = "vpc"

  tags = merge(local.tags, {
    Name = "eip-${var.prefixo}-loja-nat-${var.regiao_abreviada}"
  })
}

resource "aws_nat_gateway" "loja" {
  count = 1

  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.publica[local.zonas[0]].id

  tags = merge(local.tags, {
    Name = "nat-${var.prefixo}-loja-virtual-${var.regiao_abreviada}"
  })

  depends_on = [aws_internet_gateway.loja]
}

resource "aws_vpc_peering_connection" "hub" {
  vpc_id      = aws_vpc.loja.id
  peer_vpc_id = data.aws_vpc.hub.id
  auto_accept = true

  tags = merge(local.tags, {
    Name = "pcx-${var.prefixo}-loja-virtual-hub-${var.regiao_abreviada}"
  })
}

resource "aws_route_table" "publica" {
  vpc_id = aws_vpc.loja.id

  tags = merge(local.tags, {
    Name = "rt-${var.prefixo}-loja-publica-${var.regiao_abreviada}"
  })
}

resource "aws_route_table" "privada" {
  vpc_id = aws_vpc.loja.id

  tags = merge(local.tags, {
    Name = "rt-${var.prefixo}-loja-privada-${var.regiao_abreviada}"
  })
}

resource "aws_route" "publica_internet" {
  route_table_id         = aws_route_table.publica.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.loja.id
}

resource "aws_route" "privada_internet" {
  route_table_id         = aws_route_table.privada.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.loja[0].id
}

resource "aws_route" "loja_para_hub" {
  for_each = {
    publica = aws_route_table.publica.id
    privada = aws_route_table.privada.id
  }

  route_table_id            = each.value
  destination_cidr_block    = data.aws_vpc.hub.cidr_block
  vpc_peering_connection_id = aws_vpc_peering_connection.hub.id
}

resource "aws_route" "hub_para_loja" {
  route_table_id            = data.aws_route_table.hub.id
  destination_cidr_block    = var.faixa_spoke
  vpc_peering_connection_id = aws_vpc_peering_connection.hub.id
}

resource "aws_route_table_association" "publica" {
  for_each = merge(
    { for zona, s in aws_subnet.publica : "publica-${zona}" => s.id },
    { for zona, s in aws_subnet.dados : "dados-${zona}" => s.id },
  )

  subnet_id      = each.value
  route_table_id = aws_route_table.publica.id
}

resource "aws_route_table_association" "privada" {
  for_each = aws_subnet.privada

  subnet_id      = each.value.id
  route_table_id = aws_route_table.privada.id
}
