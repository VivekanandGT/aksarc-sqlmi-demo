terraform {
  required_version = ">= 1.9.0"

  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
    azuread = { source = "hashicorp/azuread", version = "~> 3.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
    tls     = { source = "hashicorp/tls", version = "~> 4.0" }
    time    = { source = "hashicorp/time", version = "~> 0.12" }
  }

  # Values come from -backend-config at init time (see .github/workflows/20-foundation.yml).
  # Authentication follows ARM_USE_OIDC (pipeline) or the signed-in az CLI user (local runs).
  backend "azurerm" {
    use_azuread_auth = true
  }
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy = true
    }
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
  subscription_id = local.cfg.azure.subscription_id
  tenant_id       = local.cfg.azure.tenant_id
}

provider "azuread" {
  tenant_id = local.cfg.azure.tenant_id
}
