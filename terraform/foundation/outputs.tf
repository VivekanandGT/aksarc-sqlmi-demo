output "resource_group" { value = azurerm_resource_group.demo.name }
output "key_vault_name" { value = azurerm_key_vault.kv.name }
output "acr_login_server" { value = azurerm_container_registry.acr.login_server }
output "entra_client_id" { value = azuread_application.app.client_id }
output "aks_admin_group_object_id" { value = azuread_group.aks_admins.object_id }
output "app_url" { value = local.app_url }
