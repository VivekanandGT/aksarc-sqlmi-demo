# Run ONCE on the jumpbox (VM1), as administrator, after 01-install-runner-tools.ps1.
# Registers a GitHub Actions self-hosted runner as a Windows service with the label 'azlocal'.
# Get the token from: GitHub repo > Settings > Actions > Runners > New self-hosted runner (valid 1 hour).

param(
    [Parameter(Mandatory)] [string]$RepoUrl,      # e.g. https://github.com/anunta-coe/aksarc-sqlmi-demo
    [Parameter(Mandatory)] [string]$Token,
    [string]$RunnerVersion = '2.321.0',           # update to the version shown on the GitHub page
    [string]$RunnerDir     = 'C:\actions-runner',
    [string]$Name          = $env:COMPUTERNAME
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

New-Item -ItemType Directory -Force -Path $RunnerDir | Out-Null
Set-Location $RunnerDir
$zip = "actions-runner-win-x64-$RunnerVersion.zip"
Invoke-WebRequest "https://github.com/actions/runner/releases/download/v$RunnerVersion/$zip" -OutFile $zip -UseBasicParsing
Expand-Archive $zip -DestinationPath $RunnerDir -Force

.\config.cmd --unattended --url $RepoUrl --token $Token --name $Name `
    --labels "azlocal" --work "_work" --runasservice --replace

Write-Host "`nRunner registered. In GitHub > Settings > Actions > Runners it should show 'Idle' with labels self-hosted, Windows, X64, azlocal." -ForegroundColor Green
Write-Host "If tools are not found in jobs, restart the service:  Get-Service actions.runner.* | Restart-Service"
