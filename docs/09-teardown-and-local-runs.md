# 09 - Teardown and running without GitHub

## Destroy everything

Actions → **99 - Destroy everything** → type `DESTROY`.

1. **Cluster side** (self-hosted, `scripts/99-destroy.ps1`): deletes, in order, the app namespace, SQL MI, data controller, data custom location, Arc data extension, MetalLB load balancer, and the AKS cluster (`az aksarc delete --yes`, 10-20 min). Each step is skipped if its object is already gone.
2. **Terraform destroy** (GitHub-hosted): removes the resource group, Key Vault (purged), ACR, app registration, group and role assignments.

Not removed: the Terraform state storage and the pipeline identity created by bootstrap. Remove them manually if the project is finished:

```powershell
az group delete -n rg-aksarc-demo-tfstate --yes
az ad app delete --id <AZURE_CLIENT_ID>
```

Also delete the DNS record, and release the reserved IPs with the network team.

To remove only the cluster side and keep the cluster: `./scripts/99-destroy.ps1 -KeepCluster`.

## Running the modules locally on VM1 (no GitHub)

Same scripts, same order; you sign in as yourself instead of the pipeline identity. You need the rights described in [02-prerequisites.md](02-prerequisites.md).

```powershell
pwsh
cd C:\aks\aksarc-sqlmi-demo
az login
az account set -s <subscription id>
$env:TFSTATE_RESOURCE_GROUP  = 'rg-aksarc-demo-tfstate'
$env:TFSTATE_STORAGE_ACCOUNT = '<from bootstrap output>'
$env:TFSTATE_CONTAINER       = 'tfstate'

./scripts/10-platform-check.ps1
./scripts/20-foundation.ps1 -Action plan
./scripts/20-foundation.ps1 -Action apply
./scripts/30-aks.ps1
./scripts/40-arc-data.ps1
./scripts/50-sqlmi.ps1
./scripts/60-data.ps1
./scripts/70-app.ps1

cd tests
python -m pytest -m "not resilience" -v
python -m pytest -m resilience -v -s

# teardown
cd ..
./scripts/99-destroy.ps1
./scripts/20-foundation.ps1 -Action destroy
```

For local Terraform runs your own account needs Storage Blob Data Contributor on the state storage account. To read Key Vault secrets, your account must be in the admin group (`entra.admins`).
