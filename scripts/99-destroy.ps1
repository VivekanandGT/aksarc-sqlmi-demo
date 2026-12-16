# Module 99 - Remove everything this repo created on the cluster side, then the AKS cluster.
# Terraform (resource group, Key Vault, ACR, Entra objects) is destroyed afterwards by 99-destroy.yml.
param([switch]$KeepCluster)
. "$PSScriptRoot/common.ps1"

$rg   = $env:CFG_NAMING_RESOURCE_GROUP
$name = $env:CFG_AKS_NAME
foreach ($e in 'aksarc','arcdata','customlocation','k8s-extension','k8s-runtime','connectedk8s') { az extension add -n $e --upgrade --yes --only-show-errors }

function Step([string]$What, [scriptblock]$Do) {
    Write-Step $What
    if (Test-Command $Do) { Write-Host "    done" } else { Write-Host "    skipped (not found or already removed)" -ForegroundColor Yellow }
}

if (Test-Command { az aksarc show -g $rg -n $name }) {
    Use-Kubeconfig
    Step "Delete app namespace"     { kubectl delete namespace $env:CFG_APP_NAMESPACE --wait=true --timeout=5m }
    Step "Delete SQL MI"            { az sql mi-arc delete -g $rg -n $env:CFG_SQLMI_NAME }
    Step "Delete data controller"   { az arcdata dc delete -g $rg -n $env:CFG_ARC_DATA_DATA_CONTROLLER --yes }
    Step "Delete data custom location" { az customlocation delete -g $rg -n $env:CFG_ARC_DATA_CUSTOM_LOCATION --yes }
    Step "Delete Arc data extension" { az k8s-extension delete -g $rg -c $name --cluster-type connectedClusters -n $env:CFG_ARC_DATA_EXTENSION_NAME --yes }
    $uri = (Get-ConnectedClusterId).TrimStart('/')
    Step "Delete MetalLB load balancer" { az k8s-runtime load-balancer delete --load-balancer-name $env:CFG_AKS_LOAD_BALANCER_NAME --resource-uri $uri --yes }
    if (-not $KeepCluster) {
        Write-Step "Delete AKS cluster '$name' (takes 10-20 min)"
        az aksarc delete -g $rg -n $name --yes
    }
} else {
    Write-Host "Cluster $name not found - nothing to remove on the cluster side."
}
Write-Host "`nCluster-side teardown complete. Run Terraform destroy next." -ForegroundColor Green
