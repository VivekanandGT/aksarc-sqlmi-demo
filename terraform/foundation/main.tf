variable "config_path" {
  description = "Path to config/env.yaml"
  type        = string
  default     = "../../config/env.yaml"
}

locals {
  cfg      = yamldecode(file(var.config_path))
  suffix   = local.cfg.naming.suffix
  kv_name  = "kv-aksdemo-${local.suffix}"
  acr_name = "acraksdemo${replace(local.suffix, "-", "")}"
  app_url  = "https://${local.cfg.app.hostname}"

  tags = {
    project = "aksarc-sqlmi-demo"
    managed = "terraform"
  }
}

data "azurerm_client_config" "current" {}
data "azuread_client_config" "current" {}

resource "azurerm_resource_group" "demo" {
  name     = local.cfg.naming.resource_group
  location = local.cfg.azure.location
  tags     = local.tags
}

# ---------- Key Vault: every generated secret and shared ID lives here ----------
resource "azurerm_key_vault" "kv" {
  name                       = local.kv_name
  location                   = azurerm_resource_group.demo.location
  resource_group_name        = azurerm_resource_group.demo.name
  tenant_id                  = local.cfg.azure.tenant_id
  sku_name                   = "standard"
  enable_rbac_authorization  = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false
  tags                       = local.tags
}

resource "azurerm_role_assignment" "kv_pipeline" {
  scope                = azurerm_key_vault.kv.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "kv_admins" {
  scope                = azurerm_key_vault.kv.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azuread_group.aks_admins.object_id
}

# RBAC takes a minute to reach Key Vault's data plane.
resource "time_sleep" "kv_rbac" {
  depends_on      = [azurerm_role_assignment.kv_pipeline]
  create_duration = "90s"
}

# ---------- Container registry ----------
resource "azurerm_container_registry" "acr" {
  name                = local.acr_name
  resource_group_name = azurerm_resource_group.demo.name
  location            = azurerm_resource_group.demo.location
  sku                 = "Basic"
  admin_enabled       = true # AKS on Azure Local pulls with these credentials
  tags                = local.tags
}

resource "azurerm_role_assignment" "acr_pipeline" {
  scope                = azurerm_container_registry.acr.id
  role_definition_name = "AcrPush"
  principal_id         = data.azurerm_client_config.current.object_id
}
