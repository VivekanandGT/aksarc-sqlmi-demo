# Module 50 - SQL Managed Instance enabled by Azure Arc, Business Critical, 3 replicas, dev licence.
. "$PSScriptRoot/common.ps1"

$rg = $env:CFG_NAMING_RESOURCE_GROUP
$ns = $env:CFG_ARC_DATA_NAMESPACE
$mi = $env:CFG_SQLMI_NAME
$sc = $env:CFG_ARC_DATA_STORAGE_CLASS

az extension add -n arcdata --upgrade --yes --only-show-errors
Use-Kubeconfig

Write-Step "SQL MI '$mi'"
if (Test-Command { kubectl get sqlmi $mi -n $ns }) {
    Write-Host "    already exists - skipping create"
} else {
    $env:AZDATA_USERNAME = $env:CFG_SQLMI_ADMIN_LOGIN
    $env:AZDATA_PASSWORD = Get-KvSecret "sql-admin-password"
    Add-MaskedValue $env:AZDATA_PASSWORD
    # --dev = development use only (no licence charge; not for production).
    # --sync-secondary-to-commit 1 keeps writes flowing while one replica is down (failover demo).
    az sql mi-arc create -g $rg -n $mi -l $env:CFG_AZURE_LOCATION `
        --custom-location $env:CFG_ARC_DATA_CUSTOM_LOCATION `
        --tier $env:CFG_SQLMI_TIER --dev `
        --replicas $env:CFG_SQLMI_REPLICAS `
        --readable-secondaries $env:CFG_SQLMI_READABLE_SECONDARIES `
        --sync-secondary-to-commit $env:CFG_SQLMI_SYNC_SECONDARY_TO_COMMIT `
        --cores-request $env:CFG_SQLMI_CORES_REQUEST --cores-limit $env:CFG_SQLMI_CORES_LIMIT `
        --memory-request $env:CFG_SQLMI_MEMORY_REQUEST --memory-limit $env:CFG_SQLMI_MEMORY_LIMIT `
        --storage-class-data $sc --storage-class-datalogs $sc --storage-class-logs $sc --storage-class-backups $sc `
        --volume-size-data $env:CFG_SQLMI_VOLUME_DATA --volume-size-datalogs $env:CFG_SQLMI_VOLUME_DATALOGS `
        --volume-size-logs $env:CFG_SQLMI_VOLUME_LOGS --volume-size-backups $env:CFG_SQLMI_VOLUME_BACKUPS
    Remove-Item env:AZDATA_PASSWORD
}

Wait-Until -What "SQL MI Ready" -TimeoutMinutes 45 -Condition {
    (kubectl get sqlmi $mi -n $ns -o jsonpath='{.status.state}') -eq 'Ready'
}

Write-Step "Expose primary and readable secondary through MetalLB"
$svcType = kubectl get svc "$mi-external-svc" -n $ns -o jsonpath='{.spec.type}'
if ($svcType -ne 'LoadBalancer') {
    Write-Host "    service type is $svcType - patching to LoadBalancer"
    # pwsh 7.3+ passes JSON quotes through as-is (no backslash escaping needed).
    kubectl patch sqlmi $mi -n $ns --type merge -p '{"spec":{"services":{"primary":{"type":"LoadBalancer"},"readableSecondaries":{"type":"LoadBalancer"}}}}'
}
Wait-Until -What "primary external IP" -TimeoutMinutes 10 -Condition {
    [bool](kubectl get svc "$mi-external-svc" -n $ns -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
}

kubectl get sqlmi -n $ns
kubectl get pods -n $ns -o wide | Select-String $mi
kubectl get svc -n $ns | Select-String $mi

Write-Step "Replica placement (one per worker expected)"
$pods  = (kubectl get pods -n $ns -o json | ConvertFrom-Json).items | Where-Object { $_.metadata.name -match "^$mi-\d+$" }
$nodes = $pods | ForEach-Object { $_.spec.nodeName }
$distinct = @($nodes | Sort-Object -Unique).Count
Write-Host "    replicas on $distinct distinct node(s)"

Use-SqlAdmin
Write-Host "    primary: $(Invoke-SqlAdmin 'SELECT @@SERVERNAME')"
Write-Host "`nModule 50 complete." -ForegroundColor Green
