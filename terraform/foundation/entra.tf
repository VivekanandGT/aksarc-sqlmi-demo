# ---------- Admin group: cluster-admin on AKS + Key Vault read ----------
data "azuread_user" "admins" {
  for_each            = toset(local.cfg.entra.admins)
  user_principal_name = each.value
}

resource "azuread_group" "aks_admins" {
  display_name     = local.cfg.entra.admin_group
  security_enabled = true
  owners           = [data.azuread_client_config.current.object_id]

  members = concat(
    [for u in data.azuread_user.admins : u.object_id],
    [data.azuread_client_config.current.object_id] # the pipeline itself
  )
}

# ---------- Microsoft Graph (for sign-in scopes) ----------
data "azuread_application_published_app_ids" "well_known" {}

# Read-only lookup: never manage (or destroy) the Microsoft Graph service principal.
data "azuread_service_principal" "msgraph" {
  client_id = data.azuread_application_published_app_ids.well_known.result["MicrosoftGraph"]
}

# ---------- The demo web app registration ----------
resource "random_uuid" "role_editor" {}
resource "random_uuid" "role_viewer" {}

resource "azuread_application" "app" {
  display_name     = local.cfg.entra.app_display_name
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]

  web {
    redirect_uris = [
      "${local.app_url}/signin-oidc",
      "${local.app_url}/signout-callback-oidc",
    ]

    logout_url = "${local.app_url}/signout-oidc"
    implicit_grant {
      id_token_issuance_enabled = true
    }
  }

  app_role {
    id                   = random_uuid.role_editor.result
    value                = "Editor"
    display_name         = "Editor"
    description          = "Can add, edit and delete records"
    allowed_member_types = ["User"]
    enabled              = true
  }

  app_role {
    id                   = random_uuid.role_viewer.result
    value                = "Viewer"
    display_name         = "Viewer"
    description          = "Read-only access"
    allowed_member_types = ["User"]
    enabled              = true
  }

  required_resource_access {
    resource_app_id = data.azuread_application_published_app_ids.well_known.result["MicrosoftGraph"]
    resource_access {
      id   = data.azuread_service_principal.msgraph.oauth2_permission_scope_ids["openid"]
      type = "Scope"
    }
    resource_access {
      id   = data.azuread_service_principal.msgraph.oauth2_permission_scope_ids["profile"]
      type = "Scope"
    }
    resource_access {
      id   = data.azuread_service_principal.msgraph.oauth2_permission_scope_ids["User.Read"]
      type = "Scope"
    }
  }
}

resource "azuread_service_principal" "app" {
  client_id                    = azuread_application.app.client_id
  app_role_assignment_required = true # only assigned users can sign in
  owners                       = [data.azuread_client_config.current.object_id]
}

# Tenant-wide consent for the sign-in scopes, so users get no consent prompt.
resource "azuread_service_principal_delegated_permission_grant" "app_signin" {
  service_principal_object_id          = azuread_service_principal.app.object_id
  resource_service_principal_object_id = data.azuread_service_principal.msgraph.object_id
  claim_values                         = ["openid", "profile", "User.Read"]
}

resource "time_rotating" "secret" {
  rotation_days = 180
}

resource "azuread_application_password" "app" {
  application_id = azuread_application.app.id
  display_name   = "pipeline-managed"
  end_date       = time_rotating.secret.rotation_rfc3339
}

# ---------- Role assignments: Editor / Viewer ----------
data "azuread_user" "editors" {
  for_each            = toset(local.cfg.entra.editors)
  user_principal_name = each.value
}

data "azuread_user" "viewers" {
  for_each            = toset(local.cfg.entra.viewers)
  user_principal_name = each.value
}

resource "azuread_app_role_assignment" "editors" {
  for_each            = data.azuread_user.editors
  app_role_id         = azuread_application.app.app_role_ids["Editor"]
  principal_object_id = each.value.object_id
  resource_object_id  = azuread_service_principal.app.object_id
}

resource "azuread_app_role_assignment" "viewers" {
  for_each            = data.azuread_user.viewers
  app_role_id         = azuread_application.app.app_role_ids["Viewer"]
  principal_object_id = each.value.object_id
  resource_object_id  = azuread_service_principal.app.object_id
}
