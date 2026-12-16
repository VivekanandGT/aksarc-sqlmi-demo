# 05 - Test cases

Automated tests are in `tests/` (pytest). **80 - Functional tests** runs TC-01 to TC-22 and is safe at any time. **85 - Resilience tests** runs TC-30 to TC-33; these are disruptive, so run them when nobody is using the demo. Results are uploaded as JUnit XML artifacts.

## Automated - functional (workflow 80)

| ID | Area | Test | Pass criteria |
| --- | --- | --- | --- |
| TC-01 | Cluster | All nodes Ready | control-plane + workers all Ready |
| TC-02 | Cluster | Worker count | ≥ `aks.node_count` |
| TC-03 | Network | MetalLB pool | configured range present |
| TC-04 | Arc | Arc agents | all `azure-arc` pods Running |
| TC-05 | Data | Data controller | state Ready |
| TC-06 | Data | SQL MI | state Ready |
| TC-07 | HA | Replica placement | 3 replicas on 3 different nodes |
| TC-08 | HA | Replication | AdventureWorksLT SYNCHRONIZED on all replicas |
| TC-09 | Data | Sample data | ≥ 847 customers |
| TC-10 | CRUD | App login can add, read, update and delete | insert → update → delete a test row as `demoapp` |
| TC-11 | Security | Reporting login is read-only | `pbireader` reads; DELETE is refused |
| TC-12 | HA | Readable secondary | secondary endpoint is READ_ONLY |
| TC-13 | App | Replicas | 3 ready |
| TC-14 | HA | Spread | 3 app pods on 3 nodes |
| TC-15 | Network | Service IP | equals `app.lb_ip` |
| TC-16 | Network | DNS | hostname resolves to `app.lb_ip` |
| TC-17 | Security | TLS | certificate valid for hostname, TLS 1.2+ |
| TC-18 | App | Health | `/healthz` = 200 |
| TC-19 | Security | Sign-in required | `/` redirects to login.microsoftonline.com for this tenant |
| TC-20 | Security | API without key | 401 |
| TC-21 | Security | API wrong key | 401 |
| TC-22 | API | API data | 200, row count equals database |

## Automated - resilience (workflow 85)

Each test probes `/healthz` every 0.5 s while it breaks something, and prints the measured availability.

| ID | Scenario | Pass criteria |
| --- | --- | --- |
| TC-30 | Delete one app pod | availability ≥ 98%, back to 3 replicas |
| TC-31 | Delete the SQL primary pod | new primary elected, writes work again in < 180 s, row written before failover intact |
| TC-32 | Drain the worker running an app pod | availability ≥ 95%; node uncordoned; app and SQL MI back to full strength |
| TC-33 | Rolling restart of the app | availability ≥ 98% |

## Manual - user interface (record screenshots as evidence)

| ID | Steps | Expected |
| --- | --- | --- |
| M-01 | Open the app, sign in as an Editor | Badge **Editor**; Add/Edit/Delete visible |
| M-02 | Add a customer | Success banner; appears at the top of the list |
| M-03 | Edit that customer | Success banner; Modified = now |
| M-04 | Delete that customer | Success banner; gone from list |
| M-05 | Try deleting a seeded customer with orders | Clear "has sales orders" message |
| M-06 | Sign in as a Viewer (InPrivate) | Badge **Viewer**; no edit buttons |
| M-07 | Sign in as a user with no role | Entra refuses access (assignment required) |
| M-08 | Refresh repeatedly | Footer pod/node name changes |
| M-09 | Run TC-31 while watching the app | SQL primary badge changes; app keeps working |
| M-10 | Power BI via API key | Data loads, refresh shows a newly added customer |
| M-11 | Power BI via SQL secondary | Tables load as `pbireader` |

## Running tests manually on VM1

```powershell
cd C:\aks\aksarc-sqlmi-demo
az login
python -m pip install -r tests/requirements.txt
cd tests
python -m pytest -m "not resilience" -v           # functional
python -m pytest -m resilience -v -s              # disruptive
python -m pytest -k tc31 -v -s                    # one test
```
