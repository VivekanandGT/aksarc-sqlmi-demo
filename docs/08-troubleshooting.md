# 08 - Troubleshooting

## Pipeline and identity

| Symptom | Cause | Fix |
| --- | --- | --- |
| `AADSTS70021: No matching federated identity record` | Subject mismatch | Job uses environment `demo` and the repo/org names match the bootstrap parameters; re-run bootstrap with the correct names |
| Job stays *Queued* | Runner offline or wrong label | VM1 runner service running; labels include `azlocal` |
| `pwsh`/`az`/`kubectl` not found in a job | Runner started before tools were installed | `Get-Service actions.runner.* \| Restart-Service` |
| Terraform `Authorization_RequestDenied` on Entra objects | Graph permissions missing | Re-run step 5 of `02-bootstrap-azure.ps1` as an Entra admin |
| Terraform 403 writing Key Vault secrets | RBAC propagation | Re-run module 20 (a 90 s wait is built in) |
| Terraform 403 on state | Missing Storage Blob Data Contributor | Re-run bootstrap step 4 |

## Platform and AKS

| Symptom | Cause | Fix |
| --- | --- | --- |
| Module 10: resource bridge not Running | Host problem | Fix the bridge first (cluster roles on the node, then restart) |
| Module 10: IP answers ping | IP in use | Choose other IPs in `env.yaml`, reserve them |
| `az aksarc create` fails on IP | Control-plane IP inside the VM pool or in use | Pick an unused IP outside 172.16.10.235-250 |
| Cluster shows Failed / `APIServerNotOnline` after a host crash | Control-plane VMs not recovered | On the host: stop the workers, restart the control-plane VMs, wait 5 min, start the workers |
| Service has no external IP | MetalLB range exhausted or IP outside range | `kubectl get ipaddresspools.metallb.io -A`; `app.lb_ip` must be inside the range |

## Data and app

| Symptom | Cause | Fix |
| --- | --- | --- |
| Data controller stuck not Ready | Image pull / storage | `kubectl get pods -n arc-data`; `kubectl describe pod <pod> -n arc-data` |
| `az sql mi-arc create` rejects a flag | CLI extension version | `az extension update -n arcdata`; `az sql mi-arc create --help`; adjust `50-sqlmi.ps1` |
| Restore fails: logical file name | Sample backup changed | The `RESTORE FILELISTONLY` output in the log shows the names; update the MOVE names in `60-data.ps1` |
| App pods `ImagePullBackOff` | Pull secret wrong | Re-run module 70 (it refreshes `acr-pull` from the ACR admin credentials) |
| App pods `Pending` (spread) | Fewer schedulable workers than replicas | Uncordon nodes, or lower `app.replicas` |
| `CrashLoopBackOff` | Config / cert / SQL | `kubectl logs -n demo-app <pod> --previous` |
| Sign-in error AADSTS50105 | User not assigned a role | Add the UPN to `entra.editors` or `entra.viewers`, re-run module 20 |
| Sign-in error AADSTS50011 | Redirect URI mismatch | `app.hostname` in env.yaml must equal the URL used; re-run module 20 |
| Badge says "No role" | Old token | Sign out and in again |
| Power BI SSL trust error | Certificate not trusted | [06-powerbi.md](06-powerbi.md) route 1, step 1 |

## Useful commands (VM1)

```powershell
cd C:\aks\aksarc-sqlmi-demo; . .\scripts\common.ps1; Use-Kubeconfig
kubectl get pods -A | Select-String -NotMatch "Running|Completed"
kubectl get events -n <ns> --sort-by=.lastTimestamp | Select-Object -Last 20
kubectl logs <pod> -n <ns> --tail 50 --previous
```
