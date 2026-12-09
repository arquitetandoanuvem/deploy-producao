mock_provider "aws" {}

run "cria_as_quatro_areas_como_resource_groups" {
  command = plan

  assert {
    condition     = toset(keys(aws_resourcegroups_group.area)) == toset(["gerenciamento", "seguranca", "identidade", "conectividade"])
    error_message = "A landing zone de plataforma precisa ter exatamente as areas gerenciamento, seguranca, identidade e conectividade."
  }

  assert {
    condition = alltrue([
      for area, rg in aws_resourcegroups_group.area : rg.name == "rg-arquitetandoanuvem-${area}-sae1"
    ])
    error_message = "Os resource groups precisam seguir o padrao rg-<prefixo>-<area>-<regiao>."
  }

  assert {
    condition = alltrue([
      for area, rg in aws_resourcegroups_group.area :
      contains(jsondecode(rg.resource_query[0].query).TagFilters, { Key = "Area", Values = [area] })
    ])
    error_message = "Cada resource group precisa reunir os recursos pela tag Area da sua area."
  }
}

run "recursos_tem_as_tags_obrigatorias" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for rg in aws_resourcegroups_group.area : [
        for tag in var.tags_obrigatorias : lookup(rg.tags, tag, "") != ""
      ]
    ]))
    error_message = "Todo resource group precisa ter as tags obrigatorias preenchidas."
  }

  assert {
    condition = alltrue([
      for rg in aws_resourcegroups_group.area : rg.tags["LandingZone"] == "plataforma" && rg.tags["GerenciadoPor"] == "terraform"
    ])
    error_message = "As tags LandingZone e GerenciadoPor precisam ser plataforma e terraform."
  }

  assert {
    condition = alltrue([
      for tag in var.tags_obrigatorias : lookup(aws_vpc.hub.tags, tag, "") != "" && lookup(aws_vpc.spoke.tags, tag, "") != ""
    ])
    error_message = "As VPCs precisam ter as tags obrigatorias preenchidas."
  }
}

run "guarda_corpos_restringem_regiao_e_exigem_tags" {
  command = plan

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_policy.regioes_permitidas.policy).Statement :
      s.Effect == "Deny" && s.Condition.StringNotEquals["aws:RequestedRegion"] == ["sa-east-1"]
    ])
    error_message = "O guarda-corpo de regioes precisa negar tudo fora de sa-east-1."
  }

  assert {
    condition     = contains(jsondecode(aws_iam_policy.regioes_permitidas.policy).Statement[0].NotAction, "iam:*")
    error_message = "O guarda-corpo de regioes precisa liberar os servicos globais, como o IAM."
  }

  assert {
    condition     = length(jsondecode(aws_iam_policy.tags_obrigatorias.policy).Statement) == 12
    error_message = "O guarda-corpo de tags precisa de uma regra por tag obrigatoria e por tipo de recurso: 3 tags x 4 acoes."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(aws_iam_policy.tags_obrigatorias.policy).Statement : [
        for chave, valor in s.Condition.Null : trimprefix(chave, "aws:RequestTag/") if s.Effect == "Deny" && valor == "true"
      ]
    ])) == toset(["LandingZone", "CentroCusto", "Ambiente"])
    error_message = "O guarda-corpo de tags precisa negar a criacao sem LandingZone, CentroCusto ou Ambiente."
  }
}

run "rede_hub_spoke" {
  command = apply

  assert {
    condition     = aws_vpc.hub.cidr_block == "10.10.0.0/16" && aws_vpc.spoke.cidr_block == "10.11.0.0/16"
    error_message = "O hub precisa usar 10.10.0.0/16 e o spoke 10.11.0.0/16."
  }

  assert {
    condition = alltrue([
      aws_vpc.hub.tags["Name"] == "vpc-arquitetandoanuvem-hub-sae1",
      aws_vpc.spoke.tags["Name"] == "vpc-arquitetandoanuvem-spoke-sae1",
      aws_vpc.hub.tags["Area"] == "conectividade",
      aws_vpc.spoke.tags["Area"] == "conectividade",
    ])
    error_message = "As VPCs precisam seguir o padrao de nome e pertencer a area de conectividade."
  }

  assert {
    condition = tomap({ for nome, s in aws_subnet.hub : nome => s.cidr_block }) == tomap({
      firewall      = "10.10.0.0/26"
      transit       = "10.10.0.64/27"
      compartilhada = "10.10.1.0/24"
    })
    error_message = "O hub precisa ter as sub-redes firewall 10.10.0.0/26, transit 10.10.0.64/27 e compartilhada 10.10.1.0/24."
  }

  assert {
    condition = tomap({ for nome, s in aws_subnet.spoke : nome => s.cidr_block }) == tomap({
      app   = "10.11.1.0/24"
      dados = "10.11.2.0/24"
    })
    error_message = "O spoke precisa ter as sub-redes app 10.11.1.0/24 e dados 10.11.2.0/24."
  }

  assert {
    condition     = alltrue([for s in merge(aws_subnet.hub, aws_subnet.spoke) : s.availability_zone == "sa-east-1a"])
    error_message = "As sub-redes precisam ficar na zona sa-east-1a."
  }

  assert {
    condition = length(aws_vpc_security_group_ingress_rule.redes_internas) == 6 && alltrue([
      for r in aws_vpc_security_group_ingress_rule.redes_internas : contains(["10.10.0.0/16", "10.11.0.0/16"], r.cidr_ipv4)
    ])
    error_message = "Os security groups so podem aceitar entrada das faixas do hub e do spoke."
  }

  assert {
    condition = alltrue([
      aws_vpc_peering_connection.hub_spoke.vpc_id == aws_vpc.hub.id,
      aws_vpc_peering_connection.hub_spoke.peer_vpc_id == aws_vpc.spoke.id,
      aws_vpc_peering_connection.hub_spoke.auto_accept,
    ])
    error_message = "O peering precisa ligar o hub ao spoke e ser aceito automaticamente."
  }

  assert {
    condition = anytrue([for r in aws_route_table.hub.route : r.cidr_block == "10.11.0.0/16"]) && anytrue([
      for r in aws_route_table.spoke.route : r.cidr_block == "10.10.0.0/16"
    ])
    error_message = "As tabelas de rotas precisam levar ao outro lado pelo peering, nos dois sentidos."
  }

  assert {
    condition     = length(aws_route_table_association.hub) == 3 && length(aws_route_table_association.spoke) == 2
    error_message = "Toda sub-rede precisa estar associada a tabela de rotas da sua VPC."
  }
}

run "bloqueia_regiao_fora_da_lista" {
  command = plan

  variables {
    regiao = "us-east-1"
    zona   = "us-east-1a"
  }

  expect_failures = [aws_resourcegroups_group.area]
}

run "bloqueia_zona_de_outra_regiao" {
  command = plan

  variables {
    zona = "us-east-1a"
  }

  expect_failures = [aws_vpc.hub]
}

run "bloqueia_tag_obrigatoria_que_os_recursos_nao_tem" {
  command = plan

  variables {
    tags_obrigatorias = ["LandingZone", "Projeto"]
  }

  expect_failures = [aws_resourcegroups_group.area]
}

run "bloqueia_prefixo_fora_do_padrao" {
  command = plan

  variables {
    prefixo = "Arquitetandoanuvem"
  }

  expect_failures = [var.prefixo]
}

run "bloqueia_lista_de_regioes_vazia" {
  command = plan

  variables {
    regioes_permitidas = []
  }

  expect_failures = [var.regioes_permitidas]
}

run "bloqueia_centro_de_custo_vazio" {
  command = plan

  variables {
    centro_custo = " "
  }

  expect_failures = [var.centro_custo]
}

run "bloqueia_ambiente_vazio" {
  command = plan

  variables {
    ambiente = ""
  }

  expect_failures = [var.ambiente]
}

run "bloqueia_faixas_sobrepostas" {
  command = plan

  variables {
    faixa_spoke = "10.10.0.0/16"
  }

  expect_failures = [aws_vpc.hub]
}

run "bloqueia_faixa_que_nao_e_16" {
  command = plan

  variables {
    faixa_hub = "10.10.0.0/24"
  }

  expect_failures = [var.faixa_hub]
}

run "descricoes_e_tags_aceitas_pelo_resource_groups" {
  command = plan

  assert {
    condition     = alltrue([for rg in aws_resourcegroups_group.area : can(regex("^[\\sa-zA-Z0-9_.-]*$", rg.description))])
    error_message = "A descricao de um resource group so aceita letras sem acento, numeros, espacos, ponto, hifen e sublinhado."
  }

  assert {
    condition = alltrue(flatten([
      for rg in aws_resourcegroups_group.area : [for valor in values(rg.tags) : can(regex("^[\\p{L}\\p{Z}\\p{N}_.:/=+@-]*$", valor))]
    ]))
    error_message = "Os valores de tag nao aceitam virgula nem outros caracteres fora do padrao da AWS."
  }
}
