mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111122223333"
      arn        = "arn:aws:sts::111122223333:assumed-role/Administrador/sessao"
    }
  }

  mock_data "aws_iam_session_context" {
    defaults = {
      issuer_arn = "arn:aws:iam::111122223333:role/Administrador"
    }
  }

  mock_data "aws_vpc" {
    defaults = {
      id         = "vpc-0123456789abcdef0"
      cidr_block = "10.10.0.0/16"
    }
  }

  mock_data "aws_route_table" {
    defaults = {
      id = "rtb-0123456789abcdef0"
    }
  }

  mock_data "aws_rds_engine_version" {
    defaults = {
      version_actual         = "16.8"
      parameter_group_family = "aurora-postgresql16"
    }
  }
}

override_resource {
  target          = aws_rds_cluster.loja
  override_during = plan
  values = {
    master_user_secret = [{
      kms_key_id    = "arn:aws:kms:sa-east-1:111122223333:key/teste"
      secret_arn    = "arn:aws:secretsmanager:sa-east-1:111122223333:secret:rds!cluster-teste"
      secret_status = "active"
    }]
  }
}

override_resource {
  target          = aws_iam_role.observabilidade
  override_during = plan
  values = {
    arn = "arn:aws:iam::111122223333:role/arquitetandoanuvem-loja-observabilidade"
  }
}

variables {
  ip_cloud_shell = "203.0.113.10"
  ip_liberado    = "198.51.100.20"
}

run "cria_a_landing_zone_da_aplicacao" {
  command = plan

  assert {
    condition     = aws_resourcegroups_group.loja.name == "rg-arquitetandoanuvem-loja-virtual-sae1"
    error_message = "O resource group da loja precisa se chamar rg-arquitetandoanuvem-loja-virtual-sae1."
  }

  assert {
    condition     = contains(jsondecode(aws_resourcegroups_group.loja.resource_query[0].query).TagFilters, { Key = "LandingZone", Values = ["loja-virtual"] })
    error_message = "O resource group da loja precisa reunir os recursos pela tag LandingZone=loja-virtual."
  }

  assert {
    condition     = alltrue([for tag in ["LandingZone", "CentroCusto", "Ambiente"] : lookup(aws_vpc.loja.tags, tag, "") != ""])
    error_message = "A VPC da loja precisa das tags obrigatorias da plataforma."
  }

  assert {
    condition     = aws_vpc.loja.tags["LandingZone"] == "loja-virtual"
    error_message = "A tag LandingZone da loja precisa ser loja-virtual."
  }
}

run "vpc_dedicada_ligada_ao_hub" {
  command = plan

  assert {
    condition     = aws_vpc.loja.cidr_block == "10.12.0.0/16" && aws_vpc.loja.tags["Name"] == "vpc-arquitetandoanuvem-loja-virtual-sae1"
    error_message = "A loja precisa de uma VPC propria vpc-arquitetandoanuvem-loja-virtual-sae1 em 10.12.0.0/16."
  }

  assert {
    condition     = length(distinct([for s in aws_subnet.privada : s.availability_zone])) == 2 && length(aws_subnet.publica) == 2 && length(aws_subnet.dados) == 2
    error_message = "A VPC precisa de sub-redes publicas, privadas e de dados em duas zonas."
  }

  assert {
    condition     = aws_vpc_peering_connection.hub.peer_vpc_id == "vpc-0123456789abcdef0" && aws_vpc_peering_connection.hub.auto_accept
    error_message = "A VPC da loja precisa de peering aceito com a VPC hub da plataforma."
  }

  assert {
    condition     = aws_route.hub_para_loja.destination_cidr_block == "10.12.0.0/16" && aws_route.hub_para_loja.route_table_id == "rtb-0123456789abcdef0"
    error_message = "A tabela de rotas do hub precisa de rota para a VPC da loja."
  }

  assert {
    condition     = length(aws_nat_gateway.loja) == 1
    error_message = "Para baratear, a VPC usa um unico NAT Gateway."
  }

  assert {
    condition     = alltrue([for s in aws_subnet.publica : s.tags["kubernetes.io/role/elb"] == "1"])
    error_message = "As sub-redes publicas precisam da tag que o controller usa para achar onde criar o ALB."
  }
}

run "eks_com_nos_minimos_e_api_restrita" {
  command = plan

  assert {
    condition     = aws_eks_cluster.loja.name == "eks-arquitetandoanuvem-loja"
    error_message = "O cluster precisa se chamar eks-arquitetandoanuvem-loja."
  }

  assert {
    condition     = aws_eks_node_group.loja.scaling_config[0].desired_size == 2 && tolist(aws_eks_node_group.loja.instance_types) == tolist(["t3.medium"])
    error_message = "O node group precisa de 2 nos t3.medium."
  }

  assert {
    condition     = toset(aws_eks_cluster.loja.vpc_config[0].public_access_cidrs) == toset(["203.0.113.10/32", "198.51.100.20/32"])
    error_message = "O endpoint publico da API so pode aceitar o IP do CloudShell e o IP liberado."
  }

  assert {
    condition     = aws_eks_cluster.loja.vpc_config[0].endpoint_private_access && aws_eks_cluster.loja.vpc_config[0].endpoint_public_access
    error_message = "O cluster precisa de acesso privado para os nos e publico restrito para quem implanta."
  }

  assert {
    condition     = toset(aws_eks_cluster.loja.enabled_cluster_log_types) == toset(["api", "audit", "authenticator", "controllerManager", "scheduler"])
    error_message = "O plano de controle precisa enviar todos os tipos de log ao CloudWatch."
  }

  assert {
    condition     = jsondecode(aws_eks_addon.vpc_cni.configuration_values).enableNetworkPolicy == "true"
    error_message = "A VPC CNI precisa da network policy nativa ligada."
  }

  assert {
    condition     = aws_launch_template.nos.metadata_options[0].http_tokens == "required" && aws_launch_template.nos.metadata_options[0].http_put_response_hop_limit == 1
    error_message = "Os nos precisam de IMDSv2 obrigatorio com limite de 1 salto."
  }

  assert {
    condition     = aws_launch_template.nos.block_device_mappings[0].ebs[0].encrypted == "true"
    error_message = "O disco dos nos precisa ser criptografado."
  }
}

run "api_do_cluster_so_com_iam" {
  command = plan

  assert {
    condition     = aws_eks_cluster.loja.access_config[0].authentication_mode == "API"
    error_message = "O cluster precisa autenticar so por access entries (modo API), sem aws-auth."
  }

  assert {
    condition     = aws_eks_cluster.loja.access_config[0].bootstrap_cluster_creator_admin_permissions == false
    error_message = "O acesso de admin precisa vir de access entry explicita, nao do criador implicito."
  }

  assert {
    condition     = aws_eks_access_entry.admin["arn:aws:iam::111122223333:role/Administrador"].principal_arn == "arn:aws:iam::111122223333:role/Administrador"
    error_message = "Quem implanta precisa de access entry pelo ARN do role, nao da sessao."
  }

  assert {
    condition     = aws_eks_access_policy_association.admin["arn:aws:iam::111122223333:role/Administrador"].policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
    error_message = "Quem implanta precisa da politica AmazonEKSClusterAdminPolicy."
  }
}

run "aplicacao_usa_pod_identity_so_no_segredo" {
  command = plan

  assert {
    condition     = aws_eks_pod_identity_association.loja.namespace == "loja" && aws_eks_pod_identity_association.loja.service_account == "loja"
    error_message = "O Pod Identity da aplicacao precisa estar ligado ao ServiceAccount loja/loja."
  }

  assert {
    condition     = jsondecode(aws_iam_role.loja.assume_role_policy).Statement[0].Principal.Service == "pods.eks.amazonaws.com"
    error_message = "O role da aplicacao so pode ser assumido pelo EKS Pod Identity."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.loja_le_segredo.policy).Statement[0].Action == ["secretsmanager:GetSecretValue"]
    error_message = "A aplicacao so pode ler o valor do segredo."
  }

  assert {
    condition     = length(jsondecode(aws_iam_role_policy.loja_le_segredo.policy).Statement) == 1
    error_message = "A politica da aplicacao nao pode ter outras permissoes."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.loja_le_segredo.policy).Statement[0].Resource == "arn:aws:secretsmanager:sa-east-1:111122223333:secret:rds!cluster-teste"
    error_message = "A aplicacao so pode ler o segredo do banco."
  }

  assert {
    condition     = aws_eks_pod_identity_association.lbc.namespace == "kube-system" && aws_eks_pod_identity_association.lbc.service_account == "aws-load-balancer-controller"
    error_message = "O controller do ALB precisa do proprio Pod Identity."
  }

  assert {
    condition     = contains([for a in aws_eks_addon.observabilidade.pod_identity_association : a.service_account], "cloudwatch-agent")
    error_message = "O add-on de observabilidade precisa do proprio Pod Identity."
  }
}

run "aurora_serverless_minimo_sem_replica" {
  command = plan

  assert {
    condition     = aws_rds_cluster.loja.engine == "aurora-postgresql" && aws_rds_cluster.loja.engine_version == "16.8"
    error_message = "O banco precisa ser Aurora PostgreSQL 16."
  }

  assert {
    condition     = aws_rds_cluster.loja.serverlessv2_scaling_configuration[0].min_capacity == 0 && aws_rds_cluster.loja.serverlessv2_scaling_configuration[0].max_capacity == 2
    error_message = "O Aurora Serverless v2 precisa ir de 0 a 2 ACU."
  }

  assert {
    condition     = aws_rds_cluster.loja.serverlessv2_scaling_configuration[0].seconds_until_auto_pause == 600
    error_message = "O banco precisa pausar sozinho depois de 10 minutos parado."
  }

  assert {
    condition     = length(aws_rds_cluster_instance.loja) == 1 && aws_rds_cluster_instance.loja[0].instance_class == "db.serverless"
    error_message = "O banco precisa de uma unica instancia serverless, sem replica."
  }

  assert {
    condition     = aws_rds_cluster.loja.manage_master_user_password && aws_rds_cluster.loja.storage_encrypted
    error_message = "A senha precisa ser gerada e guardada pelo Aurora no Secrets Manager, com disco criptografado."
  }

  assert {
    condition     = aws_rds_cluster.loja.enabled_cloudwatch_logs_exports == toset(["postgresql"])
    error_message = "O Aurora precisa exportar o log postgresql."
  }

  assert {
    condition     = one([for p in aws_rds_cluster_parameter_group.loja.parameter : p.value if p.name == "rds.force_ssl"]) == "1"
    error_message = "O banco precisa exigir TLS."
  }
}

run "banco_e_alb_so_para_os_dois_ips" {
  command = plan

  assert {
    condition     = toset([for r in aws_vpc_security_group_ingress_rule.banco_ips : r.cidr_ipv4]) == toset(["203.0.113.10/32", "198.51.100.20/32"])
    error_message = "O banco so pode aceitar os dois IPs liberados vindos de fora."
  }

  assert {
    condition     = alltrue([for r in aws_vpc_security_group_ingress_rule.banco_ips : r.from_port == 5432 && r.to_port == 5432])
    error_message = "O banco so pode abrir a porta 5432."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.banco_nos.from_port == 5432
    error_message = "Os nos do cluster precisam alcancar o banco na porta 5432."
  }

  assert {
    condition     = aws_rds_cluster_instance.loja[0].publicly_accessible
    error_message = "O banco segue a regra original: acessivel so pelos dois IPs, alem do cluster."
  }

  assert {
    condition     = output.fontes_liberadas == ["203.0.113.10/32", "198.51.100.20/32"]
    error_message = "O ALB precisa receber como origem so os dois IPs."
  }
}

run "imagem_imutavel_com_scan" {
  command = plan

  assert {
    condition     = aws_ecr_repository.loja.image_tag_mutability == "IMMUTABLE" && aws_ecr_repository.loja.image_scanning_configuration[0].scan_on_push
    error_message = "O ECR precisa de tags imutaveis e scan na entrada."
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.loja.policy).rules[0].selection.countNumber == 5
    error_message = "O ECR precisa manter so as 5 ultimas imagens."
  }
}

run "logs_vao_para_a_area_de_seguranca" {
  command = plan

  assert {
    condition     = aws_cloudwatch_log_group.eks.name == "/aws/eks/eks-arquitetandoanuvem-loja/cluster" && aws_cloudwatch_log_group.banco.name == "/aws/rds/cluster/aurora-arquitetandoanuvem-loja/postgresql"
    error_message = "Os log groups precisam ter os nomes que o EKS e o Aurora usam."
  }

  assert {
    condition     = toset(keys(aws_cloudwatch_log_group.conteineres)) == toset(["application", "dataplane", "host", "performance"])
    error_message = "Os logs dos conteineres precisam dos log groups do Container Insights."
  }

  assert {
    condition = alltrue([
      for g in concat([aws_cloudwatch_log_group.eks, aws_cloudwatch_log_group.banco], values(aws_cloudwatch_log_group.conteineres)) :
      g.retention_in_days == 30 && g.tags["Area"] == "seguranca" && g.tags["LandingZone"] == "plataforma" && g.tags["Origem"] == "loja-virtual"
    ])
    error_message = "Todo log group precisa de 30 dias de retencao e aparecer na area de seguranca da plataforma."
  }
}

run "sem_ip_liberado_so_o_cloud_shell_entra" {
  command = plan

  variables {
    ip_liberado = ""
  }

  assert {
    condition     = aws_eks_cluster.loja.vpc_config[0].public_access_cidrs == toset(["203.0.113.10/32"])
    error_message = "Sem IP liberado, so o CloudShell alcanca a API."
  }

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.banco_ips) == 1
    error_message = "Sem IP liberado, so o CloudShell alcanca o banco."
  }
}

run "recusa_ip_liberado_invalido" {
  command = plan

  variables {
    ip_liberado = "999.1.1.1"
  }

  expect_failures = [var.ip_liberado]
}

run "recusa_liberar_a_internet_inteira" {
  command = plan

  variables {
    ip_liberado = "0.0.0.0"
  }

  expect_failures = [var.ip_liberado]
}

run "recusa_ip_do_cloud_shell_vazio" {
  command = plan

  variables {
    ip_cloud_shell = ""
  }

  expect_failures = [var.ip_cloud_shell]
}

run "recusa_vpc_sobreposta_ao_hub" {
  command = plan

  variables {
    faixa_spoke = "10.10.0.0/16"
  }

  expect_failures = [aws_vpc.loja]
}
