# 01 - Architecture

## Components

| Component | Where | Created by |
| --- | --- | --- |
| Azure Local cluster INAZLPRICLU, custom location PRILAB, logical network AZL-PRI-LN, Arc resource bridge | On-premises, AZLPRI-RG | Existing (prerequisite) |
| Jumpbox VM1 (172.16.10.237) with GitHub self-hosted runner | Azure Local VM | Bootstrap |
| Terraform state storage + pipeline identity (Entra app with GitHub OIDC) | Azure, `rg-aksarc-demo-tfstate` | `bootstrap/02-bootstrap-azure.ps1` |
| Resource group, Key Vault, Container Registry | Azure, `naming.resource_group` | Module 20 (Terraform) |
| Entra app registration (Editor/Viewer roles), admin security group, role assignments | Entra ID | Module 20 (Terraform) |
| AKS cluster (Azure RBAC), MetalLB pool | Azure Local | Module 30 |
| Arc data services extension, data custom location, data controller | AKS namespace `arc-data` | Module 40 |
| SQL MI Business Critical, 3 replicas | AKS namespace `arc-data` | Module 50 |
| AdventureWorksLT, `demoapp` and `pbireader` logins | SQL MI | Module 60 |
| Web app (3 replicas), secrets, TLS, LoadBalancer service | AKS namespace `demo-app` | Module 70 |

## Request flow

1. A browser resolves `app.hostname` through the domain DNS server to `app.lb_ip`.
2. MetalLB answers ARP for that IP and forwards port 443 to one of 3 app pods (one per worker).
3. The app redirects unauthenticated users to Entra ID; the returned token carries the user's app role.
4. The app reads and writes SQL through the in-cluster service `sqlmi-demo-external-svc`, which always points at the current primary replica.
5. The primary commits each write synchronously to at least 1 secondary (`sync_secondary_to_commit: 1`), so a failover loses no committed data.
6. Power BI reads either `GET /api/customers` with an `x-api-key` header, or the readable secondary on port 1433.

## Identity and secrets model

- **Pipelines → Azure:** GitHub OIDC federated credential on the pipeline app. No client secret is stored in GitHub.
- **Pipeline rights:** Contributor + Role Based Access Control Administrator on the subscription; Graph application permissions to create the app registration, group and role assignments.
- **All generated secrets** (SQL passwords, API key, Entra client secret, TLS certificate and key, AKS SSH key) are created by Terraform and stored only in Key Vault. Scripts read them at run time and mask them in logs.
- **People:** members of the admin group get cluster-admin through Azure RBAC on the connected cluster, and read access to Key Vault secrets.
- **App users:** only users assigned the Editor or Viewer app role can sign in (`app_role_assignment_required = true`).

## Why both Terraform and the Azure CLI

Terraform owns everything with stable provider support and a clean destroy (Azure resources, Entra objects, generated credentials). The hybrid services (AKS on Azure Local, the Arc data extension, the data controller, SQL MI enabled by Arc) are created with their first-party `az` extensions, which are the documented and supported path. Every CLI step checks whether the object already exists, so each module can be re-run safely.

## Scope limit

AZLHCI02 is offline, so the platform has one physical host. The demo proves pod-level and VM-node-level resilience; host-level HA needs the second node.
