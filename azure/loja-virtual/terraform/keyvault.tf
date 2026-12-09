resource "azurerm_key_vault" "loja" {
  name                          = "kv-arqnuvem-loja-${random_string.sufixo.result}"
  resource_group_name           = azurerm_resource_group.loja.name
  location                      = azurerm_resource_group.loja.location
  tenant_id                     = data.azurerm_client_config.atual.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  public_network_access_enabled = true
  purge_protection_enabled      = false
  soft_delete_retention_days    = 7
  tags                          = local.tags

  network_acls {
    default_action = "Deny"
    bypass         = "None"
    ip_rules       = local.cidrs_liberados
  }
}

resource "azurerm_role_assignment" "key_vault_quem_implanta" {
  scope                = azurerm_key_vault.loja.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.atual.object_id
}

resource "azurerm_role_assignment" "key_vault_certificados_quem_implanta" {
  scope                = azurerm_key_vault.loja.id
  role_definition_name = "Key Vault Certificates Officer"
  principal_id         = data.azurerm_client_config.atual.object_id
}

resource "time_sleep" "propagacao_rbac" {
  depends_on      = [azurerm_role_assignment.key_vault_quem_implanta, azurerm_role_assignment.key_vault_certificados_quem_implanta]
  create_duration = "90s"
}

resource "azurerm_key_vault_secret" "senha_banco" {
  name         = "senha-banco"
  value        = random_password.banco.result
  key_vault_id = azurerm_key_vault.loja.id
  content_type = "senha do administrador lojaadmin do PostgreSQL"

  depends_on = [time_sleep.propagacao_rbac]
}

resource "azurerm_key_vault_certificate" "loja_tls" {
  name         = "loja-tls"
  key_vault_id = azurerm_key_vault.loja.id

  certificate_policy {
    issuer_parameters {
      name = "Self"
    }

    key_properties {
      exportable = true
      key_type   = "RSA"
      key_size   = 2048
      reuse_key  = false
    }

    lifetime_action {
      action {
        action_type = "AutoRenew"
      }

      trigger {
        days_before_expiry = 30
      }
    }

    secret_properties {
      content_type = "application/x-pem-file"
    }

    x509_certificate_properties {
      subject            = "CN=${local.fqdn_loja}"
      validity_in_months = 12
      key_usage          = ["digitalSignature", "keyEncipherment"]
      extended_key_usage = ["1.3.6.1.5.5.7.3.1"]

      subject_alternative_names {
        dns_names = [local.fqdn_loja]
      }
    }
  }

  depends_on = [time_sleep.propagacao_rbac]
}
