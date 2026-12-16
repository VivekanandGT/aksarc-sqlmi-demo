# Module 20 - Terraform foundation (resource group, Key Vault, ACR, Entra app, roles, secrets).
# The pipeline runs Terraform directly (20-foundation.yml); this script is the local equivalent.
param([ValidateSet('plan','apply','destroy')][string]$Action = 'apply')
. "$PSScriptRoot/common.ps1"

foreach ($v in 'TFSTATE_RESOURCE_GROUP','TFSTATE_STORAGE_ACCOUNT','TFSTATE_CONTAINER') {
    if (-not (Get-Item "env:$v" -ErrorAction SilentlyContinue)) { throw "Set `$env:$v first (values printed by bootstrap/02-bootstrap-azure.ps1)." }
}

# Local runs authenticate as the signed-in az CLI user instead of OIDC.
$env:ARM_USE_OIDC = 'false'
$env:ARM_USE_CLI = 'true'
$env:ARM_SUBSCRIPTION_ID = $env:CFG_AZURE_SUBSCRIPTION_ID
$env:ARM_TENANT_ID = $env:CFG_AZURE_TENANT_ID

Push-Location "$PSScriptRoot/../terraform/foundation"
try {
    terraform init -input=false -reconfigure `
        -backend-config="resource_group_name=$env:TFSTATE_RESOURCE_GROUP" `
        -backend-config="storage_account_name=$env:TFSTATE_STORAGE_ACCOUNT" `
        -backend-config="container_name=$env:TFSTATE_CONTAINER" `
        -backend-config="key=foundation-$($env:CFG_NAMING_SUFFIX).tfstate"
    switch ($Action) {
        'plan'    { terraform plan -input=false }
        'apply'   { terraform apply -input=false -auto-approve; terraform output }
        'destroy' { terraform destroy -input=false -auto-approve }
    }
} finally { Pop-Location }
