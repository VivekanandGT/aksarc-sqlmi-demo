# 03 - One-time setup

Do these steps once. Total time: about 1 hour.

## Step 1 - Create the GitHub repository and push the code

On any machine with Git (VM1 after step 2 works too):

```powershell
cd C:\aks\aksarc-sqlmi-demo          # the extracted repository folder
git init -b main
git add .
git commit -m "Initial import: AKS on Azure Local + Arc SQL MI demo"
# create an EMPTY private repo first in GitHub (no README), then:
git remote add origin https://github.com/<org>/aksarc-sqlmi-demo.git
git push -u origin main
```

With the GitHub CLI instead: `gh repo create <org>/aksarc-sqlmi-demo --private --source . --push`.

The **00 - Validate (CI)** workflow starts automatically and must pass.

## Step 2 - Install tools on the jumpbox (VM1)

RDP to VM1 (172.16.10.237), open **Windows PowerShell as Administrator**:

```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
C:\aks\aksarc-sqlmi-demo\bootstrap\01-install-runner-tools.ps1
```

Open a **new** window and check:

```powershell
pwsh --version; git --version; python --version; az --version; terraform version; kubectl version --client; sqlcmd --version
```

## Step 3 - Bootstrap Azure and Entra (subscription Owner + Entra admin)

```powershell
az login
cd C:\aks\aksarc-sqlmi-demo
.\bootstrap\02-bootstrap-azure.ps1 -GitHubOrg <org> -GitHubRepo aksarc-sqlmi-demo
```

What it creates:

| Object | Purpose |
| --- | --- |
| `rg-aksarc-demo-tfstate` + storage account + container `tfstate` | Terraform state |
| App registration `gh-aksarc-sqlmi-demo-pipeline` + service principal | Pipeline identity |
| Federated credentials for `ref:refs/heads/main` and `environment:demo` | GitHub OIDC sign-in, no secrets |
| Contributor + Role Based Access Control Administrator on the subscription | Create resources and role assignments |
| Storage Blob Data Contributor on the state account | Terraform state access |
| Graph app permissions: Application.ReadWrite.OwnedBy, Application.Read.All, Group.ReadWrite.All, User.Read.All, AppRoleAssignment.ReadWrite.All, DelegatedPermissionGrant.ReadWrite.All | Terraform creates the app registration, group, role assignments and consent |

It prints six values. Set them as **repository variables** (Settings → Secrets and variables → Actions → **Variables**), or run the printed `gh variable set` commands:

`AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TFSTATE_RESOURCE_GROUP`, `TFSTATE_STORAGE_ACCOUNT`, `TFSTATE_CONTAINER`

## Step 4 - GitHub environment

Settings → Environments → **New environment** → name `demo`. Optional: add yourself under *Required reviewers*, so every module waits for approval before it touches Azure.

The environment name must stay `demo`: the OIDC federated credential trusts exactly that name.

## Step 5 - Register the self-hosted runner on VM1

GitHub → Settings → Actions → Runners → **New self-hosted runner** → Windows. Copy the token from the page (valid 1 hour). On VM1, PowerShell as Administrator:

```powershell
C:\aks\aksarc-sqlmi-demo\bootstrap\03-register-runner.ps1 -RepoUrl https://github.com/<org>/aksarc-sqlmi-demo -Token <token>
```

The runner shows **Idle** with labels `self-hosted, Windows, X64, azlocal`. It runs as a Windows service and needs no inbound ports.

## Step 6 - Review configuration

Edit `config/env.yaml` (every line marked `CHANGE`), commit and push:

```powershell
git add config/env.yaml
git commit -m "Environment values"
git push
```

## Step 7 - First run

Actions → **Deploy all (end to end)** → Run workflow (leave *run_resilience* unticked for the first run). Expected duration: 2-3 hours, most of it AKS, data controller and SQL MI provisioning.

When it finishes: download the artifact **app-tls-certificate**, trust it on client machines (see [06-powerbi.md](06-powerbi.md)), and open `https://<app.hostname>`.
