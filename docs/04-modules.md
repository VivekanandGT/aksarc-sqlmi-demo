# 04 - Module reference

Every module is idempotent: if an object already exists it is left alone, so a failed module can simply be re-run. Each runs from **Actions → <module> → Run workflow**, or locally on VM1 (see [09](09-teardown-and-local-runs.md)). `CFG_*` variables come from `config/env.yaml` through `scripts/load_config.py`.

---

## 10 - Platform check (`scripts/10-platform-check.ps1`)

**Purpose:** stop early if the platform is not ready.

Commands it runs:

```powershell
az account set -s <subscription>
az provider show -n <provider> --query registrationState      # registers any that are missing:
az provider register -n <provider> --wait
az resource show -g AZLPRI-RG -n PRILAB --resource-type Microsoft.ExtendedLocation/customLocations
az resource show -g AZLPRI-RG -n AZL-PRI-LN --resource-type Microsoft.AzureStackHCI/logicalNetworks
az resource list -g AZLPRI-RG --resource-type Microsoft.ResourceConnector/appliances   # bridge status must be Running
Test-Connection <each reserved IP> -Count 1                    # must NOT answer
Resolve-DnsName <app.hostname>                                 # must return app.lb_ip
```

**Pass:** "Platform check passed." Any failure is listed with the reason.

---

## 20 - Foundation (`terraform/foundation`, workflow `20-foundation.yml`)

**Purpose:** everything in Azure and Entra that Terraform manages well.

| Resource | Name |
| --- | --- |
| Resource group | `naming.resource_group` |
| Key Vault (RBAC) | `kv-aksdemo-<suffix>` |
| Container registry (Basic, admin user on) | `acraksdemo<suffix>` |
| Entra security group (cluster admins + pipeline) | `entra.admin_group` |
| App registration + service principal, redirect URIs, ID tokens, Editor/Viewer roles, Graph sign-in scopes with tenant consent, assignment required | `entra.app_display_name` |
| Client secret (180-day rotation) | stored in Key Vault |
| Role assignments: users → Editor/Viewer | from `entra.editors` / `entra.viewers` |
| Generated: 3 SQL passwords, data-controller UI password, API key, app TLS cert + key, AKS SSH key | Key Vault secrets |

Pipeline commands:

```bash
terraform init -backend-config="resource_group_name=$TFSTATE_RESOURCE_GROUP" \
  -backend-config="storage_account_name=$TFSTATE_STORAGE_ACCOUNT" \
  -backend-config="container_name=$TFSTATE_CONTAINER" -backend-config="key=foundation-<suffix>.tfstate"
terraform plan -out=tfplan
terraform apply -auto-approve tfplan
```

Run with **action = plan** first to review. Key Vault secret names are listed in `terraform/foundation/secrets.tf`.

**Verify:** `az keyvault secret list --vault-name kv-aksdemo-<suffix> -o table` shows 16 secrets.

---

## 30 - AKS cluster (`scripts/30-aks.ps1`)

**Purpose:** AKS on Azure Local with Azure RBAC (no portal token prompts), admin group access, MetalLB.

```powershell
az aksarc create -n <aks.name> -g <rg> --custom-location <PRILAB id> --vnet-ids <AZL-PRI-LN id> `
  --aad-admin-group-object-ids <admin group> --enable-azure-rbac --ssh-key-value <from Key Vault> `
  --control-plane-ip <ip> --control-plane-count 1 --node-count 3 --node-vm-size Standard_D8s_v3 --kubernetes-version 1.32.9
az aksarc get-credentials -g <rg> -n <aks.name> --admin --file <temp>\kubeconfig
az role assignment create --assignee-object-id <group> --role "Azure Arc Kubernetes Cluster Admin" --scope <connected cluster id>
az role assignment create --assignee-object-id <group> --role "Azure Arc Enabled Kubernetes Cluster User Role" --scope <connected cluster id>
az k8s-runtime load-balancer enable --resource-uri <connected cluster id>
az k8s-runtime load-balancer create --load-balancer-name <lb> --resource-uri <id> --addresses <range> --advertise-mode ARP
```

**Waits for:** provisioning Succeeded (≤60 min), all nodes Ready, MetalLB pool present.

**Verify:** `kubectl get nodes` (4 Ready), `kubectl get ipaddresspools.metallb.io -A`. In the portal, Kubernetes resources → Namespaces opens with your Entra sign-in, with no token prompt.

---

## 40 - Arc data controller (`scripts/40-arc-data.ps1`)

```powershell
az connectedk8s enable-features -g <rg> -n <aks> --features cluster-connect custom-locations --custom-locations-oid <Custom Locations RP object id>
az k8s-extension create -g <rg> -c <aks> --cluster-type connectedClusters --name arc-data-services `
  --extension-type microsoft.arcdataservices --release-train stable --auto-upgrade false --scope cluster `
  --release-namespace arc-data --config Microsoft.CustomLocation.ServiceAccount=sa-arc-bootstrapper
az customlocation create -g <rg> -n <arc_data.custom_location> -l centralindia --namespace arc-data `
  --host-resource-id <connected cluster id> --cluster-extension-ids <extension id>
az arcdata dc create -g <rg> -n <dc> -l centralindia --connectivity-mode direct --custom-location <cl> `
  --profile-name azure-arc-aks-hci --storage-class default --auto-upload-metrics false --auto-upload-logs false
```

**Waits for:** extension Succeeded, data controller **Ready** (≤45 min).

**Verify:** `kubectl get datacontrollers -n arc-data` → Ready.

---

## 50 - SQL Managed Instance (`scripts/50-sqlmi.ps1`)

```powershell
$env:AZDATA_USERNAME = 'sqladmin'; $env:AZDATA_PASSWORD = <Key Vault sql-admin-password>
az sql mi-arc create -g <rg> -n sqlmi-demo -l centralindia --custom-location <cl> --tier BusinessCritical --dev `
  --replicas 3 --readable-secondaries 2 --sync-secondary-to-commit 1 `
  --cores-request 2 --cores-limit 4 --memory-request 8Gi --memory-limit 8Gi `
  --storage-class-data default --storage-class-datalogs default --storage-class-logs default --storage-class-backups default `
  --volume-size-data 20Gi --volume-size-datalogs 20Gi --volume-size-logs 5Gi --volume-size-backups 20Gi
# only if the services are not LoadBalancer:
kubectl patch sqlmi sqlmi-demo -n arc-data --type merge -p '{"spec":{"services":{"primary":{"type":"LoadBalancer"},"readableSecondaries":{"type":"LoadBalancer"}}}}'
```

`--dev` = development use only, no licence charge. `--sync-secondary-to-commit 1` keeps writes flowing while one replica is down.

**Verify:** `kubectl get sqlmi -n arc-data` → Ready; 3 pods on 3 different workers; `sqlmi-demo-external-svc` and `sqlmi-demo-secondary-external-svc` have MetalLB IPs.

---

## 60 - Sample data and logins (`scripts/60-data.ps1`)

```powershell
sqlcmd -S <primary ip>,1433 -U sqladmin -C -Q "SELECT @@SERVERNAME"          # primary pod name
Invoke-WebRequest <sample_backup_url> -OutFile AdventureWorksLT2022.bak
kubectl cp AdventureWorksLT2022.bak arc-data/<primary pod>:/var/opt/mssql/data/AdventureWorksLT2022.bak -c arc-sqlmi
sqlcmd ... -Q "RESTORE DATABASE [AdventureWorksLT] FROM DISK='/var/opt/mssql/data/AdventureWorksLT2022.bak' WITH MOVE 'AdventureWorksLT2022_Data' TO '/var/opt/mssql/data/AdventureWorksLT.mdf', MOVE 'AdventureWorksLT2022_Log' TO '/var/opt/mssql/data/AdventureWorksLT_log.ldf', RECOVERY"
sqlcmd ... -i sql/setup.sql -v DbName=AdventureWorksLT AppPassword=<kv> PbiPassword=<kv>
```

`sql/setup.sql` creates `demoapp` (read/write), `pbireader` (read-only) and the `DataProtectionKeys` table. It is safe to re-run, and resets both passwords to the Key Vault values.

**Waits for:** 3 replicas SYNCHRONIZED. **Verify:** 847 customers.

---

## 70 - Build and deploy app (`scripts/70-app.ps1`)

```powershell
az acr build -r acraksdemo<suffix> -t demoapp:<git sha> ./app
kubectl create namespace demo-app
kubectl create secret docker-registry acr-pull -n demo-app --docker-server <acr>.azurecr.io --docker-username <acr user> --docker-password <acr pw>
kubectl create secret generic demoapp-secrets -n demo-app --from-literal=sqlConn=... --from-literal=clientSecret=... --from-literal=apiKey=...
kubectl create secret tls demoapp-tls -n demo-app --cert tls.crt --key tls.key
kubectl apply -f <rendered k8s/demoapp.yaml>
kubectl rollout status deploy/demoapp -n demo-app --timeout=10m
```

All `create secret` commands use `--dry-run=client -o yaml | kubectl apply -f -`, so re-runs update them in place. The YAML spreads the 3 replicas across workers (`DoNotSchedule`), keeps at least 2 running during disruptions (PodDisruptionBudget), and pins the service to `app.lb_ip`.

**Artifact:** `app-tls-certificate` (public certificate for client trust).

---

## 80 / 85 - Tests

See [05-test-cases.md](05-test-cases.md).

## 99 - Destroy

See [09-teardown-and-local-runs.md](09-teardown-and-local-runs.md).
