output "resource_groups" {
  description = "Resource groups da landing zone de plataforma, por área."
  value       = { for area, rg in azurerm_resource_group.area : area => rg.name }
}

output "policies" {
  description = "Nomes das atribuições de policy criadas na assinatura."
  value = concat(
    [
      azurerm_subscription_policy_assignment.regioes_permitidas.name,
      azurerm_subscription_policy_assignment.regioes_permitidas_rg.name,
    ],
    [for p in azurerm_subscription_policy_assignment.tag_obrigatoria : p.name],
  )
}

output "rede" {
  description = "VNets, sub-redes e peerings da rede hub-spoke."
  value = {
    hub   = { nome = azurerm_virtual_network.hub.name, faixa = var.faixa_hub, sub_redes = local.sub_redes_hub }
    spoke = { nome = azurerm_virtual_network.spoke.name, faixa = var.faixa_spoke, sub_redes = local.sub_redes_spoke }
  }
}

output "workspace_logs" {
  description = "Workspace de logs do RG de segurança, usado pelas landing zones de aplicação."
  value       = azurerm_log_analytics_workspace.seguranca.name
}
