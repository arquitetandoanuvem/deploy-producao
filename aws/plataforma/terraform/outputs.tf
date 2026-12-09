output "resource_groups" {
  description = "Resource groups da landing zone de plataforma, por área."
  value       = { for area, rg in aws_resourcegroups_group.area : area => rg.name }
}

output "guarda_corpos" {
  description = "ARNs das policies IAM de guarda-corpo, para anexar aos grupos das equipes."
  value = {
    regioes_permitidas = aws_iam_policy.regioes_permitidas.arn
    tags_obrigatorias  = aws_iam_policy.tags_obrigatorias.arn
  }
}

output "rede" {
  description = "VPCs, sub-redes e peering da rede hub-spoke."
  value = {
    hub     = { id = aws_vpc.hub.id, faixa = var.faixa_hub, sub_redes = local.sub_redes_hub }
    spoke   = { id = aws_vpc.spoke.id, faixa = var.faixa_spoke, sub_redes = local.sub_redes_spoke }
    peering = aws_vpc_peering_connection.hub_spoke.id
  }
}
