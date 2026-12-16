# Run ONCE by a person who is Owner on the subscription AND Privileged Role Administrator
# (or Global Administrator) in Entra ID. Creates:
#   - Terraform state storage (resource group + storage account + container)
#   - The pipeline identity (Entra app + service principal) with GitHub OIDC federated credentials
#   - Azure role assignments and Microsoft Graph application permissions for the pipeline
# Works in Windows PowerShell 5.1 or pwsh. Prints the GitHub variables to set at the end.

param(
    [Parameter(Mandatory)] [string]$GitHubOrg,          # e.g. anunta-coe
    [Parameter(Mandatory)] [string]$GitHubRepo,         # e.g. aksarc-sqlmi-demo
    [string]$SubscriptionId = '312a4d43-8474-4f11-8687-d943ae5d7cc5',
    [string]$Location       = 'centralindia',
    [string]$StateRg        = 'rg-aksarc-demo-tfstate',
    [string]$StateAccount   = ('sttfaksdemo' + (Get-Random -Minimum 1000 -Maximum 9999)),
    [string]$PipelineApp    = 'gh-aksarc-sqlmi-demo-pipeline',
    [string]$Environment    = 'demo'
)
$ErrorActionPreference = 'Stop'

az account set -s $SubscriptionId
$tenantId = az account show --query tenantId -o tsv

Write-Host "1. Terraform state storage" -ForegroundColor Cyan
az group create -n $StateRg -l $Location -o none
$existing = az storage account list -g $StateRg --query "[0].name" -o tsv
if ($existing) { $StateAccount = $existing } else {
    az storage account create -n $StateAccount -g $StateRg -l $Location --sku Standard_LRS `
        --min-tls-version TLS1_2 --allow-blob-public-access false -o none
}
az storage container create -n tfstate --account-name $StateAccount --auth-mode key -o none
$saId = az storage account show -n $StateAccount -g $StateRg --query id -o tsv

Write-Host "2. Pipeline identity '$PipelineApp'" -ForegroundColor Cyan
$appId = az ad app list --display-name $PipelineApp --query "[0].appId" -o tsv
if (-not $appId) { $appId = az ad app create --display-name $PipelineApp --query appId -o tsv }
$spId = az ad sp list --filter "appId eq '$appId'" --query "[0].id" -o tsv
if (-not $spId) { $spId = az ad sp create --id $appId --query id -o tsv }

Write-Host "3. GitHub OIDC federated credentials" -ForegroundColor Cyan
$subjects = @{
    'gh-main'        = "repo:$GitHubOrg/${GitHubRepo}:ref:refs/heads/main"
    'gh-environment' = "repo:$GitHubOrg/${GitHubRepo}:environment:$Environment"
}
$existingFc = az ad app federated-credential list --id $appId --query "[].name" -o tsv
foreach ($n in $subjects.Keys) {
    if ($existingFc -contains $n) { continue }
    $f = Join-Path $env:TEMP "fc-$n.json"
    @{ name = $n; issuer = 'https://token.actions.githubusercontent.com'; subject = $subjects[$n]; audiences = @('api://AzureADTokenExchange') } |
        ConvertTo-Json | Set-Content $f -Encoding ascii
    az ad app federated-credential create --id $appId --parameters "@$f" -o none
}

Write-Host "4. Azure roles (subscription scope)" -ForegroundColor Cyan
$sub = "/subscriptions/$SubscriptionId"
foreach ($role in 'Contributor','Role Based Access Control Administrator') {
    az role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal --role $role --scope $sub -o none
}
az role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal `
    --role 'Storage Blob Data Contributor' --scope $saId -o none

Write-Host "5. Microsoft Graph application permissions (direct app-role assignments)" -ForegroundColor Cyan
$graphSp = az ad sp show --id 00000003-0000-0000-c000-000000000000 --query id -o tsv
$perms = 'Application.ReadWrite.OwnedBy','Application.Read.All','Group.ReadWrite.All','User.Read.All',
         'AppRoleAssignment.ReadWrite.All','DelegatedPermissionGrant.ReadWrite.All'
$assigned = az rest --method GET --url "https://graph.microsoft.com/v1.0/servicePrincipals/$spId/appRoleAssignments" --query "value[].appRoleId" -o tsv
foreach ($p in $perms) {
    $roleId = az ad sp show --id 00000003-0000-0000-c000-000000000000 --query "appRoles[?value=='$p'].id | [0]" -o tsv
    if ($assigned -contains $roleId) { continue }
    $body = Join-Path $env:TEMP "ara.json"
    @{ principalId = $spId; resourceId = $graphSp; appRoleId = $roleId } | ConvertTo-Json | Set-Content $body -Encoding ascii
    az rest --method POST --url "https://graph.microsoft.com/v1.0/servicePrincipals/$spId/appRoleAssignments" `
        --headers "Content-Type=application/json" --body "@$body" -o none
    Write-Host "   granted $p"
}

Write-Host "`nDone. Set these GitHub repository variables (Settings > Secrets and variables > Actions > Variables):" -ForegroundColor Green
$vars = [ordered]@{
    AZURE_CLIENT_ID         = $appId
    AZURE_TENANT_ID         = $tenantId
    AZURE_SUBSCRIPTION_ID   = $SubscriptionId
    TFSTATE_RESOURCE_GROUP  = $StateRg
    TFSTATE_STORAGE_ACCOUNT = $StateAccount
    TFSTATE_CONTAINER       = 'tfstate'
}
$vars.GetEnumerator() | ForEach-Object { "  {0,-24} {1}" -f $_.Key, $_.Value }
Write-Host "`nOr with the GitHub CLI:"
$vars.GetEnumerator() | ForEach-Object { "  gh variable set $($_.Key) --body `"$($_.Value)`" --repo $GitHubOrg/$GitHubRepo" }
