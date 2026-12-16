# 02 - Prerequisites

Module 10 checks most of these automatically and fails with a clear list if anything is missing.

## Platform

- Azure Local cluster registered and healthy; **Arc resource bridge = Running**.
- Custom location (`azure_local.custom_location`) provisioned.
- Logical network (`azure_local.logical_network`) with **Static** IP allocation.
- AKS on Azure Local supported on the cluster's current solution version (apply pending updates first).

## Capacity

The new cluster adds 1 control-plane VM (4 vCPU, 8 GB) and 3 workers (8 vCPU, 32 GB each): about 28 vCPU and 100 GB RAM. AZLHCI01 has 32 physical cores, and the manually built cluster AKSLocalAnunta already uses about 50 vCPU. **Delete or scale down AKSLocalAnunta before the first run**, or the host will be heavily CPU-overcommitted.

## Network (reserve with the network team)

| Item | Default in env.yaml | Rule |
| --- | --- | --- |
| AKS control-plane IP | 172.16.10.216 | In the subnet, outside the VM pool (172.16.10.235-250), unused |
| MetalLB range (8 IPs) | 172.16.10.208-172.16.10.215 | Same rules; must not overlap the old range 172.16.10.224-231 |
| App IP | 172.16.10.211 | Inside the MetalLB range |
| DNS A record | anuntademoapp-iac.atmsl.com → 172.16.10.211 | On the domain DNS server (172.16.10.51) |
| Outbound from VM1 | HTTPS to github.com, *.actions.githubusercontent.com, Azure, Microsoft Container Registry, PyPI, python.org, releases.hashicorp.com, dl.k8s.io | For the runner and tool downloads |

Create the DNS record on the domain controller:

```powershell
Add-DnsServerResourceRecordA -ZoneName "atmsl.com" -Name "anuntademoapp-iac" -IPv4Address "172.16.10.211"
```

## Access rights (for the one-time bootstrap only)

- **Owner** on the subscription (creates role assignments for the pipeline).
- **Privileged Role Administrator** or **Global Administrator** in Entra ID (grants Microsoft Graph application permissions to the pipeline).
- Admin on the GitHub organization or repository (variables, environments, runners).

After bootstrap, people only need to run pipelines.

## Users

The UPNs listed in `entra.admins`, `entra.editors` and `entra.viewers` must already exist in the tenant.

## Software

The jumpbox (VM1) gets everything from `bootstrap/01-install-runner-tools.ps1`: PowerShell 7, Git, Python 3.12, Azure CLI + extensions (aksarc, connectedk8s, k8s-extension, k8s-runtime, customlocation, arcdata), Terraform, kubectl, sqlcmd, pytest. Power BI Desktop goes on any machine inside the network.
