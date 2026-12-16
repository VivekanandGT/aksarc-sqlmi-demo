# AKS on Azure Local + Arc SQL MI demo, as code

This repository builds, tests and tears down the complete demo from code: an HA Kubernetes cluster on Azure Local, a Business Critical SQL Managed Instance (3 replicas) with sample data, a CRUD web app with Microsoft Entra sign-in (Editor and Viewer roles), a Power BI-ready API, and automated functional and resilience test cases. Each stage is a separate GitHub Actions pipeline, and one orchestrator pipeline runs them all in order.

| Layer | Tool |
| --- | --- |
| Azure and Entra resources (RG, Key Vault, ACR, app registration, roles, group, secrets, TLS) | Terraform (`terraform/foundation`) |
| Azure Local / AKS / Arc data / SQL MI | Azure CLI in PowerShell 7 (`scripts/*.ps1`); these services have no stable Terraform coverage |
| App deployment | Kubernetes YAML (`k8s/demoapp.yaml`) |
| Configuration | One YAML file (`config/env.yaml`) |
| Tests | Python + pytest (`tests/`) |
| Pipelines | GitHub Actions (`.github/workflows/`), OIDC to Azure, no stored secrets |

## Pipeline modules

| # | Workflow | Runs on | What it does |
| --- | --- | --- | --- |
| 00 | Validate (CI) | GitHub-hosted | terraform fmt/validate, PSScriptAnalyzer, Python lint, YAML parse, `dotnet build` |
| 10 | Platform check | self-hosted (VM1) | providers, custom location, logical network, resource bridge, free IPs, DNS |
| 20 | Foundation (Terraform) | GitHub-hosted | RG, Key Vault, ACR, Entra app + Editor/Viewer roles + users, admin group, all passwords/keys/certs |
| 30 | AKS cluster | self-hosted | AKS on Azure Local (Azure RBAC on), group access, MetalLB pool |
| 40 | Arc data controller | self-hosted | data services extension, custom location, data controller (direct mode) |
| 50 | SQL Managed Instance | self-hosted | Business Critical, 3 replicas, dev licence, LoadBalancer endpoints |
| 60 | Sample data and logins | self-hosted | AdventureWorksLT restore, replication check, `demoapp` + `pbireader` logins |
| 70 | Build and deploy app | self-hosted | `az acr build`, secrets, TLS, 3 replicas spread over workers |
| 80 | Functional tests | self-hosted | TC-01 to TC-22 (pytest) |
| 85 | Resilience tests | self-hosted | TC-30 to TC-33: pod loss, SQL failover, node drain, rolling restart |
| 99 | Destroy | both | cluster-side teardown, then `terraform destroy` |
| - | Deploy all | both | 10 → 20 → 30 → 40 → 50 → 60 → 70 → 80 (→ 85 optional) |

## Quick start

1. Read [docs/02-prerequisites.md](docs/02-prerequisites.md) and reserve the IPs and DNS name.
2. Edit `config/env.yaml` (values marked `CHANGE`).
3. Push this folder to a new GitHub repository ([docs/03-setup.md](docs/03-setup.md) step 1).
4. On VM1, run `bootstrap/01-install-runner-tools.ps1`.
5. As subscription Owner + Entra admin, run `bootstrap/02-bootstrap-azure.ps1` and set the 6 GitHub variables it prints.
6. Create the GitHub environment `demo` (optional approvers).
7. On VM1, run `bootstrap/03-register-runner.ps1`.
8. Actions → **Deploy all (end to end)** → Run workflow.
9. Trust `out/app-tls.crt` (artifact *app-tls-certificate*) on client machines, open `https://<app.hostname>`.
10. Follow [docs/07-demo-script.md](docs/07-demo-script.md) for the client demo.

## Documentation

| Doc | Content |
| --- | --- |
| [01-architecture](docs/01-architecture.md) | Components, request flow, identity and secrets model |
| [02-prerequisites](docs/02-prerequisites.md) | Platform, network, access rights, capacity |
| [03-setup](docs/03-setup.md) | One-time setup, every command |
| [04-modules](docs/04-modules.md) | Each module: purpose, exact commands, verification, re-runs |
| [05-test-cases](docs/05-test-cases.md) | Automated and manual test catalogue |
| [06-powerbi](docs/06-powerbi.md) | Power BI over the API key and over SQL |
| [07-demo-script](docs/07-demo-script.md) | Customer demo walkthrough |
| [08-troubleshooting](docs/08-troubleshooting.md) | Known issues and fixes |
| [09-teardown-and-local-runs](docs/09-teardown-and-local-runs.md) | Destroy, and running modules without GitHub |
