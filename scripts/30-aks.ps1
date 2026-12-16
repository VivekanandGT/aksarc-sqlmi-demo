# Module 30 - AKS on Azure Local cluster, Entra/Azure RBAC access, MetalLB load balancer.
. "$PSScriptRoot/common.ps1"

$rg   = $env:CFG_NAMING_RESOURCE_GROUP
$name = $env:CFG_AKS_NAME
$lrg  = $env:CFG_AZURE_LOCAL_RESOURCE_GROUP

Write-Step "CLI extensions"
foreach ($e in 'aksarc','connectedk8s','k8s-runtime') { az extension add -n $e --upgrade --yes --only-show-errors }

$clId   = az resource show -g $lrg -n $env:CFG_AZURE_LOCAL_CUSTOM_LOCATION --resource-type Microsoft.ExtendedLocation/customLocations --query id -o tsv
$lnetId = az resource show -g $lrg -n $env:CFG_AZURE_LOCAL_LOGICAL_NETWORK --resource-type Microsoft.AzureStackHCI/logicalNetworks --query id -o tsv
$adminGroup = Get-KvSecret "aks-admin-group-object-id"
$sshFile = Join-Path $WorkDir "aks_ssh.pub"
Get-KvSecret "aks-ssh-public-key" | Set-Content -Path $sshFile -NoNewline

Write-Step "AKS cluster '$name'"
if (Test-Command { az aksarc show -g $rg -n $name }) {
    Write-Host "    already exists - skipping create"
} else {
    # Azure RBAC can only be enabled at creation time on AKS for Azure Local.
    az aksarc create -n $name -g $rg `
        --custom-location $clId `
        --vnet-ids $lnetId `
        --aad-admin-group-object-ids $adminGroup `
        --enable-azure-rbac `
        --ssh-key-value $sshFile `
        --control-plane-ip $env:CFG_AKS_CONTROL_PLANE_IP `
        --control-plane-count $env:CFG_AKS_CONTROL_PLANE_COUNT `
        --node-count $env:CFG_AKS_NODE_COUNT `
        --node-vm-size $env:CFG_AKS_NODE_VM_SIZE `
        --kubernetes-version $env:CFG_AKS_KUBERNETES_VERSION
}
Wait-Until -What "cluster provisioning Succeeded" -TimeoutMinutes 60 -Condition {
    (az aksarc show -g $rg -n $name --query properties.provisioningState -o tsv) -eq 'Succeeded'
}

Write-Step "Kubeconfig and node readiness"
Use-Kubeconfig
$expected = [int]$env:CFG_AKS_CONTROL_PLANE_COUNT + [int]$env:CFG_AKS_NODE_COUNT
Wait-Until -What "$expected nodes Ready" -TimeoutMinutes 20 -Condition {
    $ready = kubectl get nodes -o jsonpath='{range .items[*]}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' |
             Where-Object { $_ -eq 'True' }
    @($ready).Count -ge $expected
}
kubectl get nodes -o wide

Write-Step "Azure RBAC for the admin group on the connected cluster"
$ccId = Get-ConnectedClusterId
foreach ($role in 'Azure Arc Kubernetes Cluster Admin','Azure Arc Enabled Kubernetes Cluster User Role') {
    if (-not (Test-Command { az role assignment create --assignee-object-id $adminGroup --assignee-principal-type Group --role $role --scope $ccId })) {
        Write-Host "    '$role' already assigned or not assignable - check in portal if needed"
    } else { Write-Host "    assigned '$role'" }
}

Write-Step "MetalLB load balancer '$env:CFG_AKS_LOAD_BALANCER_NAME' ($env:CFG_AKS_LOAD_BALANCER_RANGE)"
$uri = $ccId.TrimStart('/')
Test-Command { az k8s-runtime load-balancer enable --resource-uri $uri } | Out-Null
if (Test-Command { az k8s-runtime load-balancer show --load-balancer-name $env:CFG_AKS_LOAD_BALANCER_NAME --resource-uri $uri }) {
    Write-Host "    already exists"
} else {
    az k8s-runtime load-balancer create --load-balancer-name $env:CFG_AKS_LOAD_BALANCER_NAME --resource-uri $uri `
        --addresses $env:CFG_AKS_LOAD_BALANCER_RANGE --advertise-mode $env:CFG_AKS_LOAD_BALANCER_ADVERTISE_MODE
}
Wait-Until -What "MetalLB IP pool present" -TimeoutMinutes 10 -Condition {
    (kubectl get ipaddresspools.metallb.io -A -o jsonpath='{.items[*].spec.addresses[*]}') -match [regex]::Escape($env:CFG_AKS_LOAD_BALANCER_RANGE)
}
kubectl get ipaddresspools.metallb.io -A

Write-Host "`nModule 30 complete." -ForegroundColor Green
