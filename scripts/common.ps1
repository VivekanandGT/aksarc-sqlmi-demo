# Shared helpers, dot-sourced by every module script:  . "$PSScriptRoot/common.ps1"
# Requires PowerShell 7.3+ (pwsh). Native command failures throw because of the preference below.

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$ProgressPreference = 'SilentlyContinue'

if (-not $env:CFG_NAMING_SUFFIX) {
    # Running outside the pipeline: load config into this session.
    python "$PSScriptRoot/load_config.py" --ps | Out-String | Invoke-Expression
}

$script:WorkDir = Join-Path ([IO.Path]::GetTempPath()) "aksarc-demo"
New-Item -ItemType Directory -Force -Path $script:WorkDir | Out-Null

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

# Run a native command and return $true/$false instead of throwing (for existence checks).
function Test-Command([scriptblock]$Command) {
    $saved = $PSNativeCommandUseErrorActionPreference
    $PSNativeCommandUseErrorActionPreference = $false
    try {
        & $Command *> $null
        return ($LASTEXITCODE -eq 0)
    } finally {
        $PSNativeCommandUseErrorActionPreference = $saved
    }
}

function Wait-Until([scriptblock]$Condition, [string]$What, [int]$TimeoutMinutes = 30, [int]$IntervalSeconds = 20) {
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ((Get-Date) -lt $deadline) {
        $ok = $false
        try { $ok = & $Condition } catch { $ok = $false }
        if ($ok) { Write-Host "    $What : OK"; return }
        Write-Host "    waiting for $What ..."
        Start-Sleep -Seconds $IntervalSeconds
    }
    throw "Timed out after $TimeoutMinutes min waiting for $What"
}

function Get-KvSecret([string]$Name) {
    az keyvault secret show --vault-name $env:CFG_KV_NAME -n $Name --query value -o tsv
}

function Add-MaskedValue([string]$Value) {
    # Hide a secret in GitHub Actions logs.
    if ($env:GITHUB_ACTIONS -and $Value) {
        foreach ($line in ($Value -split "`n")) { if ($line.Trim()) { Write-Host "::add-mask::$($line.Trim())" } }
    }
}

function Get-ConnectedClusterId {
    az connectedk8s show -g $env:CFG_NAMING_RESOURCE_GROUP -n $env:CFG_AKS_NAME --query id -o tsv
}

# Admin kubeconfig for the cluster; sets $env:KUBECONFIG for this process.
function Use-Kubeconfig {
    $path = Join-Path $script:WorkDir "kubeconfig"
    Remove-Item $path -ErrorAction SilentlyContinue
    az aksarc get-credentials -g $env:CFG_NAMING_RESOURCE_GROUP -n $env:CFG_AKS_NAME --admin --file $path | Out-Null
    $env:KUBECONFIG = $path
}

function Use-SqlAdmin {
    $pw = Get-KvSecret "sql-admin-password"
    Add-MaskedValue $pw
    $env:SQLCMDPASSWORD = $pw
}

function Get-SqlPrimaryEndpoint {
    $ip = kubectl get svc "$($env:CFG_SQLMI_NAME)-external-svc" -n $env:CFG_ARC_DATA_NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].ip}'
    "$ip,1433"
}

function Invoke-SqlAdmin([string]$Query, [string]$Database = "master") {
    sqlcmd -S (Get-SqlPrimaryEndpoint) -U $env:CFG_SQLMI_ADMIN_LOGIN -C -d $Database -h -1 -W -Q "SET NOCOUNT ON; $Query"
}
