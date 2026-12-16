# Module 70 - Build the image in ACR and deploy the app (3 replicas, HTTPS, Entra sign-in).
param([string]$Tag = $(if ($env:GITHUB_SHA) { $env:GITHUB_SHA.Substring(0,8) } else { (Get-Date -Format 'yyyyMMddHHmm') }))
. "$PSScriptRoot/common.ps1"

$ns    = $env:CFG_APP_NAMESPACE
$acr   = $env:CFG_ACR_NAME
$image = "$acr.azurecr.io/$($env:CFG_APP_IMAGE_REPOSITORY):$Tag"

Write-Step "Build $image in Azure Container Registry"
az acr build -r $acr -t "$($env:CFG_APP_IMAGE_REPOSITORY):$Tag" "$PSScriptRoot/../app" --only-show-errors

Use-Kubeconfig

Write-Step "Namespace and secrets in '$ns'"
kubectl create namespace $ns --dry-run=client -o yaml | kubectl apply -f -

$acrUser = az acr credential show -n $acr --query username -o tsv
$acrPw   = az acr credential show -n $acr --query "passwords[0].value" -o tsv; Add-MaskedValue $acrPw
kubectl create secret docker-registry acr-pull -n $ns --docker-server "$acr.azurecr.io" `
    --docker-username $acrUser --docker-password $acrPw --dry-run=client -o yaml | kubectl apply -f -

$appPw   = Get-KvSecret "sql-app-password";    Add-MaskedValue $appPw
$secret  = Get-KvSecret "entra-client-secret"; Add-MaskedValue $secret
$apiKey  = Get-KvSecret "api-key";             Add-MaskedValue $apiKey
$sqlHost = "$($env:CFG_SQLMI_NAME)-external-svc.$($env:CFG_ARC_DATA_NAMESPACE).svc.cluster.local"
$sqlConn = "Server=$sqlHost,1433;Database=$($env:CFG_SQLMI_DATABASE);User Id=demoapp;Password=$appPw;Encrypt=True;TrustServerCertificate=True;ConnectRetryCount=3"
kubectl create secret generic demoapp-secrets -n $ns `
    --from-literal=sqlConn="$sqlConn" --from-literal=clientSecret="$secret" --from-literal=apiKey="$apiKey" `
    --dry-run=client -o yaml | kubectl apply -f -

$crt = Join-Path $WorkDir "tls.crt"; $key = Join-Path $WorkDir "tls.key"
Get-KvSecret "app-tls-crt" | Set-Content -Path $crt
Get-KvSecret "app-tls-key" | Set-Content -Path $key
kubectl create secret tls demoapp-tls -n $ns --cert $crt --key $key --dry-run=client -o yaml | kubectl apply -f -
Remove-Item $key

Write-Step "Render and apply k8s/demoapp.yaml"
$yaml = Get-Content "$PSScriptRoot/../k8s/demoapp.yaml" -Raw
$tokens = @{
    '__NAMESPACE__' = $ns
    '__REPLICAS__'  = $env:CFG_APP_REPLICAS
    '__IMAGE__'     = $image
    '__TENANT_ID__' = $env:CFG_AZURE_TENANT_ID
    '__CLIENT_ID__' = (Get-KvSecret "entra-client-id")
    '__LB_IP__'     = $env:CFG_APP_LB_IP
}
foreach ($t in $tokens.Keys) { $yaml = $yaml.Replace($t, $tokens[$t]) }
$rendered = Join-Path $WorkDir "demoapp.rendered.yaml"
Set-Content -Path $rendered -Value $yaml
kubectl apply -f $rendered
kubectl rollout status deploy/demoapp -n $ns --timeout=10m

Write-Step "Verify"
kubectl get pods -n $ns -o wide
$ip = kubectl get svc demoapp -n $ns -o jsonpath='{.status.loadBalancer.ingress[0].ip}'
Write-Host "    service IP: $ip (expected $env:CFG_APP_LB_IP)"
if ($ip -ne $env:CFG_APP_LB_IP) { throw "Service got $ip instead of $env:CFG_APP_LB_IP - check the IP is inside the MetalLB range and unused." }

# Publish the public certificate so client machines / Power BI can trust it.
$out = Join-Path "$PSScriptRoot/.." "out"
New-Item -ItemType Directory -Force -Path $out | Out-Null
Copy-Item $crt (Join-Path $out "app-tls.crt") -Force
Write-Host "    certificate for clients: out/app-tls.crt"
Write-Host "`nApp: https://$($env:CFG_APP_HOSTNAME)" -ForegroundColor Green
