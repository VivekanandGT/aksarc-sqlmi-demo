# Run ONCE on the jumpbox VM that will host the GitHub self-hosted runner (VM1, 172.16.10.237).
# Windows PowerShell 5.1, "Run as administrator". Installs every tool the pipeline and tests need, machine-wide.
# If a download returns 404, update the version number below to the current release.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Versions = @{
    PowerShell = '7.4.6'
    Git        = '2.47.1'
    Python     = '3.12.8'
    Terraform  = '1.9.8'
    Kubectl    = '1.32.9'
}
$Tools = 'C:\tools'
$Dl = Join-Path $env:TEMP 'runner-tools'
New-Item -ItemType Directory -Force -Path $Tools, $Dl | Out-Null

function Get-File($Url, $Name) {
    $out = Join-Path $Dl $Name
    Write-Host "Downloading $Url"
    Invoke-WebRequest $Url -OutFile $out -UseBasicParsing
    if ((Get-Item $out).Length -lt 100KB) { throw "Download of $Name looks truncated" }
    return $out
}

# 1. PowerShell 7 (pipelines use 'shell: pwsh')
$msi = Get-File "https://github.com/PowerShell/PowerShell/releases/download/v$($Versions.PowerShell)/PowerShell-$($Versions.PowerShell)-win-x64.msi" 'pwsh.msi'
Start-Process msiexec.exe -Wait -ArgumentList "/i `"$msi`" /quiet ADD_PATH=1 ENABLE_PSREMOTING=0"

# 2. Git (the runner checks out the repo)
$exe = Get-File "https://github.com/git-for-windows/git/releases/download/v$($Versions.Git).windows.1/Git-$($Versions.Git)-64-bit.exe" 'git.exe'
Start-Process $exe -Wait -ArgumentList '/VERYSILENT /NORESTART /NOCANCEL /SP-'

# 3. Python (tests, config loader)
$exe = Get-File "https://www.python.org/ftp/python/$($Versions.Python)/python-$($Versions.Python)-amd64.exe" 'python.exe'
Start-Process $exe -Wait -ArgumentList '/quiet InstallAllUsers=1 PrependPath=1 Include_test=0'

# 4. Azure CLI
$msi = Get-File 'https://aka.ms/installazurecliwindowsx64' 'azcli.msi'
Start-Process msiexec.exe -Wait -ArgumentList "/i `"$msi`" /quiet /norestart"

# 5. Terraform, kubectl, sqlcmd into C:\tools
$zip = Get-File "https://releases.hashicorp.com/terraform/$($Versions.Terraform)/terraform_$($Versions.Terraform)_windows_amd64.zip" 'terraform.zip'
Expand-Archive $zip $Tools -Force
Invoke-WebRequest "https://dl.k8s.io/release/v$($Versions.Kubectl)/bin/windows/amd64/kubectl.exe" -OutFile "$Tools\kubectl.exe" -UseBasicParsing
$zip = Get-File 'https://github.com/microsoft/go-sqlcmd/releases/latest/download/sqlcmd-windows-amd64.zip' 'sqlcmd.zip'
Expand-Archive $zip $Tools -Force

# 6. Machine PATH (the runner service reads the machine PATH at start)
$machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
foreach ($p in @($Tools, 'C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin')) {
    if ($machinePath -notlike "*$p*") { $machinePath += ";$p" }
}
[Environment]::SetEnvironmentVariable('Path', $machinePath, 'Machine')
$env:Path = $machinePath + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')

# 7. Azure CLI extensions used by the modules (installed system-wide for the runner account)
$env:AZURE_EXTENSION_DIR = 'C:\tools\az-extensions'
[Environment]::SetEnvironmentVariable('AZURE_EXTENSION_DIR', $env:AZURE_EXTENSION_DIR, 'Machine')
foreach ($e in 'aksarc','connectedk8s','k8s-extension','k8s-runtime','customlocation','arcdata') {
    & 'C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin\az.cmd' extension add -n $e --upgrade --yes --only-show-errors
}

# 8. Python packages for the tests
& 'C:\Program Files\Python312\python.exe' -m pip install --upgrade pip
& 'C:\Program Files\Python312\python.exe' -m pip install pyyaml pytest requests

Write-Host "`nInstalled. Open a NEW window and check:" -ForegroundColor Green
Write-Host "  pwsh --version; git --version; python --version; az --version; terraform version; kubectl version --client; sqlcmd --version"
