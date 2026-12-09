locals {
  confianca_pod_identity = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
    }]
  })
}

resource "aws_iam_role" "cluster" {
  name = "${var.prefixo}-loja-eks-cluster"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_iam_role_policy" "cluster_kms" {
  name = "criptografa-secrets"
  role = aws_iam_role.cluster.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["kms:Encrypt", "kms:Decrypt", "kms:ListGrants", "kms:DescribeKey"]
      Resource = aws_kms_key.loja.arn
    }]
  })
}

resource "aws_eks_cluster" "loja" {
  #checkov:skip=CKV_AWS_39:Endpoint publico limitado ao IP do CloudShell e ao IP liberado
  name                          = local.nome_cluster
  version                       = var.versao_kubernetes
  role_arn                      = aws_iam_role.cluster.arn
  enabled_cluster_log_types     = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
  bootstrap_self_managed_addons = true

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = false
  }

  vpc_config {
    subnet_ids              = [for s in aws_subnet.privada : s.id]
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = local.cidrs_liberados
  }

  encryption_config {
    resources = ["secrets"]

    provider {
      key_arn = aws_kms_key.loja.arn
    }
  }

  tags = local.tags

  depends_on = [
    aws_iam_role_policy_attachment.cluster,
    aws_iam_role_policy.cluster_kms,
    aws_cloudwatch_log_group.eks,
  ]
}

resource "aws_eks_access_entry" "admin" {
  for_each = local.administradores

  cluster_name  = aws_eks_cluster.loja.name
  principal_arn = each.value
  type          = "STANDARD"

  tags = local.tags
}

resource "aws_eks_access_policy_association" "admin" {
  for_each = local.administradores

  cluster_name  = aws_eks_cluster.loja.name
  principal_arn = aws_eks_access_entry.admin[each.key].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

resource "aws_iam_role" "nos" {
  name = "${var.prefixo}-loja-eks-nos"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "nos" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly",
  ])

  role       = aws_iam_role.nos.name
  policy_arn = each.value
}

resource "aws_launch_template" "nos" {
  name = "lt-${var.prefixo}-loja-nos"

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = 20
      volume_type           = "gp3"
      encrypted             = "true"
      delete_on_termination = "true"
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags = merge(local.tags, {
      Name = "ec2-${var.prefixo}-loja-no"
    })
  }

  tags = local.tags
}

resource "aws_eks_node_group" "loja" {
  cluster_name    = aws_eks_cluster.loja.name
  node_group_name = "ng-${var.prefixo}-loja"
  node_role_arn   = aws_iam_role.nos.arn
  subnet_ids      = [for s in aws_subnet.privada : s.id]
  ami_type        = "AL2023_x86_64_STANDARD"
  capacity_type   = "ON_DEMAND"
  instance_types  = [var.tipo_no]

  launch_template {
    id      = aws_launch_template.nos.id
    version = aws_launch_template.nos.latest_version
  }

  scaling_config {
    desired_size = var.quantidade_nos
    min_size     = 1
    max_size     = max(3, var.quantidade_nos)
  }

  update_config {
    max_unavailable = 1
  }

  tags = local.tags

  depends_on = [
    aws_iam_role_policy_attachment.nos,
    aws_route.privada_internet,
    aws_eks_addon.vpc_cni,
  ]
}

resource "aws_eks_addon" "vpc_cni" {
  cluster_name                = aws_eks_cluster.loja.name
  addon_name                  = "vpc-cni"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  configuration_values = jsonencode({
    enableNetworkPolicy = "true"
  })

  tags = local.tags
}

resource "aws_eks_addon" "basicos" {
  for_each = toset(["kube-proxy", "eks-pod-identity-agent"])

  cluster_name                = aws_eks_cluster.loja.name
  addon_name                  = each.value
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  tags = local.tags
}

resource "aws_eks_addon" "coredns" {
  cluster_name                = aws_eks_cluster.loja.name
  addon_name                  = "coredns"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  tags = local.tags

  depends_on = [aws_eks_node_group.loja]
}

resource "aws_iam_role" "observabilidade" {
  name               = "${var.prefixo}-loja-observabilidade"
  assume_role_policy = local.confianca_pod_identity

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "observabilidade" {
  role       = aws_iam_role.observabilidade.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_eks_addon" "observabilidade" {
  cluster_name                = aws_eks_cluster.loja.name
  addon_name                  = "amazon-cloudwatch-observability"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  pod_identity_association {
    role_arn        = aws_iam_role.observabilidade.arn
    service_account = "cloudwatch-agent"
  }

  tags = local.tags

  depends_on = [
    aws_eks_node_group.loja,
    aws_eks_addon.basicos,
    aws_cloudwatch_log_group.conteineres,
  ]
}

resource "aws_iam_role" "lbc" {
  name               = "${var.prefixo}-loja-load-balancer-controller"
  assume_role_policy = local.confianca_pod_identity

  tags = local.tags
}

resource "aws_iam_policy" "lbc" {
  name        = "${var.prefixo}-loja-load-balancer-controller"
  description = "Politica oficial do AWS Load Balancer Controller"
  policy      = file("${path.module}/politicas/load-balancer-controller.json")

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "lbc" {
  role       = aws_iam_role.lbc.name
  policy_arn = aws_iam_policy.lbc.arn
}

resource "aws_eks_pod_identity_association" "lbc" {
  cluster_name    = aws_eks_cluster.loja.name
  namespace       = "kube-system"
  service_account = "aws-load-balancer-controller"
  role_arn        = aws_iam_role.lbc.arn

  tags = local.tags
}

resource "aws_iam_role" "loja" {
  name               = "${var.prefixo}-loja-aplicacao"
  assume_role_policy = local.confianca_pod_identity

  tags = local.tags
}

resource "aws_iam_role_policy" "loja_le_segredo" {
  name = "le-senha-do-banco"
  role = aws_iam_role.loja.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = one(aws_rds_cluster.loja.master_user_secret[*].secret_arn)
    }]
  })
}

resource "aws_eks_pod_identity_association" "loja" {
  cluster_name    = aws_eks_cluster.loja.name
  namespace       = "loja"
  service_account = "loja"
  role_arn        = aws_iam_role.loja.arn

  tags = local.tags
}
