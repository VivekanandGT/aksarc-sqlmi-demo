# Module 40 - Arc data services extension, data custom location, data controller (direct mode).
. "$PSScriptRoot/common.ps1"

$rg   = $env:CFG_NAMING_RESOURCE_GROUP
$name = $env:CFG_AKS_NAME
$ns   = $env:CFG_ARC_DATA_NAMESPACE
$loc  = $env:CFG_AZURE_LOCATION

Write-Step "CLI extensions"
foreach ($e in 'connectedk8s','k8s-extension','customlocation','arcdata') { az extension add -n $e --upgrade --yes --only-show-errors }
Use-Kubeconfig
$ccId = Get-ConnectedClusterId

Write-Step "Enable cluster-connect and custom-locations features"
# bc313c14-... is Microsoft's 'Custom Locations RP' app, the same in every tenant.
$clOid = az ad sp show --id bc313c14-388c-4e7d-a58e-70017303ee3b --query id -o tsv
az connectedk8s enable-features -g $rg -n $name --features cluster-connect custom-locations --custom-locations-oid $clOid

Write-Step "Arc data services extension '$env:CFG_ARC_DATA_EXTENSION_NAME'"
if (Test-Command { az k8s-extension show -g $rg -c $name --cluster-type connectedClusters -n $env:CFG_ARC_DATA_EXTENSION_NAME }) {
    Write-Host "    already installed"
} else {
    az k8s-extension create -g $rg -c $name --cluster-type connectedClusters `
        --name $env:CFG_ARC_DATA_EXTENSION_NAME `
        --extension-type microsoft.arcdataservices `
        --release-train stable --auto-upgrade false `
        --scope cluster --release-namespace $ns `
        --config Microsoft.CustomLocation.ServiceAccount=sa-arc-bootstrapper
}
Wait-Until -What "extension Succeeded" -TimeoutMinutes 20 -Condition {
    (az k8s-extension show -g $rg -c $name --cluster-type connectedClusters -n $env:CFG_ARC_DATA_EXTENSION_NAME --query provisioningState -o tsv) -eq 'Succeeded'
}
$extId = az k8s-extension show -g $rg -c $name --cluster-type connectedClusters -n $env:CFG_ARC_DATA_EXTENSION_NAME --query id -o tsv

Write-Step "Data custom location '$env:CFG_ARC_DATA_CUSTOM_LOCATION'"
if (Test-Command { az customlocation show -g $rg -n $env:CFG_ARC_DATA_CUSTOM_LOCATION }) {
    Write-Host "    already exists"
} else {
    az customlocation create -g $rg -n $env:CFG_ARC_DATA_CUSTOM_LOCATION -l $loc `
        --namespace $ns --host-resource-id $ccId --cluster-extension-ids $extId
}

Write-Step "Data controller '$env:CFG_ARC_DATA_DATA_CONTROLLER'"
# 'kubectl get -o name' exits 0 with empty output when none exist (the CRD comes with the extension).
if ([bool](kubectl get datacontrollers -n $ns -o name)) {
    Write-Host "    already exists"
} else {
    $u = Get-KvSecret "dc-metrics-username"; $p = Get-KvSecret "dc-metrics-password"; Add-MaskedValue $p
    $env:AZDATA_LOGSUI_USERNAME = $u; $env:AZDATA_LOGSUI_PASSWORD = $p
    $env:AZDATA_METRICSUI_USERNAME = $u; $env:AZDATA_METRICSUI_PASSWORD = $p
    az arcdata dc create -g $rg -n $env:CFG_ARC_DATA_DATA_CONTROLLER -l $loc `
        --connectivity-mode direct `
        --custom-location $env:CFG_ARC_DATA_CUSTOM_LOCATION `
        --profile-name $env:CFG_ARC_DATA_PROFILE `
        --storage-class $env:CFG_ARC_DATA_STORAGE_CLASS `
        --auto-upload-metrics false --auto-upload-logs false
}
Wait-Until -What "data controller Ready" -TimeoutMinutes 45 -Condition {
    (kubectl get datacontrollers -n $ns -o jsonpath='{.items[0].status.state}') -eq 'Ready'
}
kubectl get datacontrollers -n $ns
kubectl get pods -n $ns

Write-Host "`nModule 40 complete." -ForegroundColor Green
