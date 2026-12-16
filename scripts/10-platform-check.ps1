# Module 10 - Verify the Azure Local platform and prerequisites before anything is created.
. "$PSScriptRoot/common.ps1"

$lrg = $env:CFG_AZURE_LOCAL_RESOURCE_GROUP
$failures = @()

Write-Step "Azure sign-in and subscription"
az account set -s $env:CFG_AZURE_SUBSCRIPTION_ID
az account show --query "{subscription:name, id:id, user:user.name}" -o table

Write-Step "Resource providers"
$providers = 'Microsoft.HybridContainerService','Microsoft.Kubernetes','Microsoft.KubernetesConfiguration',
             'Microsoft.ExtendedLocation','Microsoft.AzureArcData','Microsoft.AzureStackHCI',
             'Microsoft.ResourceConnector','Microsoft.ContainerRegistry','Microsoft.KeyVault'
foreach ($p in $providers) {
    $state = az provider show -n $p --query registrationState -o tsv
    if ($state -ne 'Registered') {
        Write-Host "    $p is $state - registering"
        az provider register -n $p --wait | Out-Null
        $state = az provider show -n $p --query registrationState -o tsv
    }
    Write-Host ("    {0,-40} {1}" -f $p, $state)
}

Write-Step "Azure Local custom location '$env:CFG_AZURE_LOCAL_CUSTOM_LOCATION'"
$cl = az resource show -g $lrg -n $env:CFG_AZURE_LOCAL_CUSTOM_LOCATION --resource-type Microsoft.ExtendedLocation/customLocations --query properties.provisioningState -o tsv
Write-Host "    provisioningState: $cl"
if ($cl -ne 'Succeeded') { $failures += "Custom location not Succeeded ($cl)" }

Write-Step "Logical network '$env:CFG_AZURE_LOCAL_LOGICAL_NETWORK'"
$lnet = az resource show -g $lrg -n $env:CFG_AZURE_LOCAL_LOGICAL_NETWORK --resource-type Microsoft.AzureStackHCI/logicalNetworks -o json | ConvertFrom-Json
$alloc = $lnet.properties.subnets[0].properties.ipAllocationMethod
Write-Host "    prefix: $($lnet.properties.subnets[0].properties.addressPrefix)  allocation: $alloc"
if ($alloc -ne 'Static') { $failures += "Logical network must use Static IP allocation (found $alloc)" }

Write-Step "Arc resource bridge"
$bridges = az resource list -g $lrg --resource-type Microsoft.ResourceConnector/appliances -o json | ConvertFrom-Json
foreach ($b in $bridges) {
    $status = az resource show --ids $b.id --query properties.status -o tsv
    Write-Host "    $($b.name): $status"
    if ($status -ne 'Running') { $failures += "Arc resource bridge $($b.name) is $status (must be Running)" }
}
if (-not $bridges) { $failures += "No Arc resource bridge found in $lrg" }

Write-Step "Reserved IPs must be free (no reply expected)"
$ips = @($env:CFG_AKS_CONTROL_PLANE_IP)
$range = $env:CFG_AKS_LOAD_BALANCER_RANGE -split '-'
$prefix = ($range[0] -split '\.')[0..2] -join '.'
$first = [int]($range[0] -split '\.')[3]; $last = [int]($range[1] -split '\.')[3]
$first..$last | ForEach-Object { $ips += "$prefix.$_" }
$aksExists = Test-Command { az aksarc show -g $env:CFG_NAMING_RESOURCE_GROUP -n $env:CFG_AKS_NAME }
foreach ($ip in $ips) {
    $busy = Test-Connection -TargetName $ip -Count 1 -Quiet -TimeoutSeconds 1
    Write-Host ("    {0,-16} {1}" -f $ip, $(if ($busy) { 'IN USE' } else { 'free' }))
    if ($busy -and -not $aksExists) { $failures += "$ip answers ping but is planned for this deployment" }
}

Write-Step "DNS name for the app"
try {
    $rec = Resolve-DnsName $env:CFG_APP_HOSTNAME -Type A -ErrorAction Stop | Select-Object -First 1
    Write-Host "    $env:CFG_APP_HOSTNAME -> $($rec.IPAddress)"
    if ($rec.IPAddress -ne $env:CFG_APP_LB_IP) { $failures += "DNS $env:CFG_APP_HOSTNAME points to $($rec.IPAddress), expected $env:CFG_APP_LB_IP" }
} catch {
    $failures += "DNS record $env:CFG_APP_HOSTNAME not found (create A record -> $env:CFG_APP_LB_IP)"
}

if ($failures) {
    Write-Host ""
    $failures | ForEach-Object { Write-Host "FAIL: $_" -ForegroundColor Red }
    throw "Platform check failed ($($failures.Count) issue(s))."
}
Write-Host "`nPlatform check passed." -ForegroundColor Green
