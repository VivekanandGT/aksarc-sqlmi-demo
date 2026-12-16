# Every credential is generated here and stored only in Key Vault.
# Passwords avoid ' ; " $ so they are safe in connection strings and sqlcmd variables.

locals {
  pw_special = "!#%*-_=+"
}

resource "random_password" "sql_admin" {
  length           = 24
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = local.pw_special
}

resource "random_password" "sql_app" {
  length           = 24
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = local.pw_special
}

resource "random_password" "sql_pbi" {
  length           = 24
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = local.pw_special
}

resource "random_password" "dc_metrics" {
  length           = 20
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = local.pw_special
}

resource "random_password" "api_key" {
  length  = 40
  special = false
}

# TLS certificate for the app (self-signed; trust tls.crt on client machines)
resource "tls_private_key" "app" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "app" {
  private_key_pem       = tls_private_key.app.private_key_pem
  validity_period_hours = 8760
  dns_names             = [local.cfg.app.hostname]
  subject {
    common_name  = local.cfg.app.hostname
    organization = "Anunta Demo"
  }
  allowed_uses = ["key_encipherment", "digital_signature", "server_auth"]
}

# SSH key for the AKS node VMs (troubleshooting only)
resource "tls_private_key" "aks_ssh" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

locals {
  kv_secrets = {
    "sql-admin-password"        = random_password.sql_admin.result
    "sql-app-password"          = random_password.sql_app.result
    "sql-pbi-password"          = random_password.sql_pbi.result
    "dc-metrics-username"       = "dcadmin"
    "dc-metrics-password"       = random_password.dc_metrics.result
    "api-key"                   = random_password.api_key.result
    "app-tls-crt"               = tls_self_signed_cert.app.cert_pem
    "app-tls-key"               = tls_private_key.app.private_key_pem
    "aks-ssh-public-key"        = tls_private_key.aks_ssh.public_key_openssh
    "aks-ssh-private-key"       = tls_private_key.aks_ssh.private_key_pem
    "entra-tenant-id"           = local.cfg.azure.tenant_id
    "entra-client-id"           = azuread_application.app.client_id
    "entra-client-secret"       = azuread_application_password.app.value
    "aks-admin-group-object-id" = azuread_group.aks_admins.object_id
    "acr-name"                  = azurerm_container_registry.acr.name
    "acr-login-server"          = azurerm_container_registry.acr.login_server
  }
}

locals {
  # Static list so for_each keys are never derived from sensitive values.
  kv_secret_names = [
    "sql-admin-password", "sql-app-password", "sql-pbi-password",
    "dc-metrics-username", "dc-metrics-password", "api-key",
    "app-tls-crt", "app-tls-key", "aks-ssh-public-key", "aks-ssh-private-key",
    "entra-tenant-id", "entra-client-id", "entra-client-secret",
    "aks-admin-group-object-id", "acr-name", "acr-login-server",
  ]
}

resource "azurerm_key_vault_secret" "s" {
  for_each     = toset(local.kv_secret_names)
  name         = each.value
  value        = local.kv_secrets[each.value]
  key_vault_id = azurerm_key_vault.kv.id
  depends_on   = [time_sleep.kv_rbac]
}
