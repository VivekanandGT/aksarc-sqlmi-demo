# 07 - Customer demo script (about 30 minutes)

**Before the session:** run **80 - Functional tests** (all green), trust the certificate on the demo laptop, and open the app in two browser windows, one signed in as the Editor and one InPrivate as the Viewer. Have the GitHub Actions page and Power BI ready.

| # | Show | Say |
| --- | --- | --- |
| 1 | GitHub → Actions → **Deploy all** run history | The whole environment is built from code: Terraform, CLI modules, YAML, tests. Rebuilding takes one click. |
| 2 | Azure portal: AKS cluster, SQL MI, Key Vault | Azure Local runs on-premises but is managed from Azure. Secrets live only in Key Vault. |
| 3 | App as Editor: add, edit, delete a customer | Entra sign-in; the role comes from Entra and controls what each user can do. |
| 4 | App as Viewer | Same data, read-only. No code change; only the Entra role differs. |
| 5 | Footer pod/node; refresh a few times | Three copies of the app on three nodes behind one IP. |
| 6 | Run **85 - Resilience tests**, or the single commands below, while refreshing the app | Kill an app pod, then the database primary: the app keeps working and the badge shows the new SQL primary. |
| 7 | Power BI: refresh after adding a customer | Live data through a secured API, or straight from a read-only database replica. |
| 8 | Test results artifact | Every claim above is an automated test with a pass/fail record. |

Manual commands for step 6 (VM1):

```powershell
kubectl delete pod -n demo-app (kubectl get pod -n demo-app -o name | Select-Object -First 1)
kubectl delete pod sqlmi-demo-0 -n arc-data          # use the pod named in the app badge
kubectl get pods -n arc-data -w
```

**Close with the scope limit:** this proves pod-level and node-level continuity on one physical host. Host-level HA needs the second Azure Local node.
