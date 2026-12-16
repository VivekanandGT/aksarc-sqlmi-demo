# 06 - Power BI

Power BI Desktop can connect two ways. Both work from any machine inside the network.

| | API with key | Direct SQL |
| --- | --- | --- |
| Endpoint | `https://<app.hostname>/api/customers` | readable secondary IP, port 1433 |
| Credential | `x-api-key` header (Key Vault `api-key`) | `pbireader` (Key Vault `sql-pbi-password`) |
| Data | customers | every AdventureWorksLT table |
| Extra step | trust the app certificate | none |

## Get the values (from VM1 or any machine signed in to Azure as an admin-group member)

```powershell
$kv = "kv-aksdemo-<suffix>"
az keyvault secret show --vault-name $kv -n api-key --query value -o tsv
az keyvault secret show --vault-name $kv -n sql-pbi-password --query value -o tsv
kubectl get svc sqlmi-demo-secondary-external-svc -n arc-data -o jsonpath='{.status.loadBalancer.ingress[0].ip}'
```

## Route 1 - API with an API key

1. **Trust the certificate.** Download the artifact *app-tls-certificate* from the last **70** run (or run `az keyvault secret show --vault-name $kv -n app-tls-crt --query value -o tsv > app-tls.crt`). Then, in PowerShell as admin on the Power BI machine:

   ```powershell
   Import-Certificate -FilePath .\app-tls.crt -CertStoreLocation Cert:\LocalMachine\Root
   ```

   Without this step, Power BI fails with *"Could not establish trust relationship for the SSL/TLS secure channel"*.
2. Restart Power BI Desktop. Go to File → Options and settings → Data source settings, find the app host, and click **Clear Permissions**.
3. Get data → **Web** → **Advanced**:
   - URL parts: `https://<app.hostname>/api/customers`
   - HTTP request header: `x-api-key` = the key
   - Authentication: **Anonymous**
4. Power Query: To Table → expand Column1 (untick "use original column name as prefix") → set types → Close & Apply.

M query alternative (Home → Advanced Editor):

```
let
    Source = Json.Document(Web.Contents("https://<app.hostname>",
        [RelativePath = "api/customers", Headers = [#"x-api-key" = "<API key>"]])),
    AsTable = Table.FromRecords(Source),
    Typed = Table.TransformColumnTypes(AsTable, {{"customerID", Int64.Type}, {"modifiedDate", type datetime}})
in
    Typed
```

## Route 2 - Direct to SQL (readable secondary)

1. Get data → **SQL Server**. Server: `<secondary ip>,1433`. Database: `AdventureWorksLT`. Mode: **Import**.
2. Credentials: **Database** → `pbireader` / password.
3. If you get an encryption error, accept the prompt to connect unencrypted, or untick *Encrypt connections* in Data source settings. SQL MI uses a self-signed certificate.
4. Select `SalesLT.Customer`, `SalesOrderHeader`, `SalesOrderDetail`, `Product` and `ProductCategory` → Load.

Reading from the secondary keeps report queries off the primary.

## Power BI Service

Publishing and scheduled refresh need an **on-premises data gateway** on a machine in this network, because both endpoints are private.
