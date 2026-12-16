# Module 60 - Restore AdventureWorksLT, wait for replication, create app/reporting logins.
. "$PSScriptRoot/common.ps1"

$ns = $env:CFG_ARC_DATA_NAMESPACE
$db = $env:CFG_SQLMI_DATABASE
Use-Kubeconfig
Use-SqlAdmin

$primary = (Invoke-SqlAdmin "SELECT @@SERVERNAME").Trim()
Write-Host "Primary replica pod: $primary"

Write-Step "Sample database '$db'"
$exists = (Invoke-SqlAdmin "SELECT COUNT(*) FROM sys.databases WHERE name = '$db'").Trim()
if ($exists -eq '1') {
    Write-Host "    already restored"
} else {
    $bak = "AdventureWorksLT2022.bak"
    Push-Location $WorkDir
    try {
        Invoke-WebRequest $env:CFG_SQLMI_SAMPLE_BACKUP_URL -OutFile $bak -UseBasicParsing
        kubectl cp $bak "${ns}/${primary}:/var/opt/mssql/data/$bak" -c arc-sqlmi
    } finally { Pop-Location }

    $files = Invoke-SqlAdmin "RESTORE FILELISTONLY FROM DISK='/var/opt/mssql/data/$bak'"
    Write-Host $files
    Invoke-SqlAdmin ("RESTORE DATABASE [$db] FROM DISK='/var/opt/mssql/data/$bak' " +
        "WITH MOVE 'AdventureWorksLT2022_Data' TO '/var/opt/mssql/data/$db.mdf', " +
        "MOVE 'AdventureWorksLT2022_Log' TO '/var/opt/mssql/data/${db}_log.ldf', RECOVERY")
    kubectl exec $primary -n $ns -c arc-sqlmi -- rm -f "/var/opt/mssql/data/$bak"
}

Write-Step "Replication to all replicas"
Wait-Until -What "$env:CFG_SQLMI_REPLICAS replicas SYNCHRONIZED" -TimeoutMinutes 15 -IntervalSeconds 15 -Condition {
    $n = (Invoke-SqlAdmin "SELECT COUNT(*) FROM sys.dm_hadr_database_replica_states WHERE DB_NAME(database_id)='$db' AND synchronization_state_desc='SYNCHRONIZED'").Trim()
    [int]$n -ge [int]$env:CFG_SQLMI_REPLICAS
}

Write-Step "Logins (demoapp read/write, pbireader read-only) and key table"
$app = Get-KvSecret "sql-app-password"; Add-MaskedValue $app
$pbi = Get-KvSecret "sql-pbi-password"; Add-MaskedValue $pbi
sqlcmd -S (Get-SqlPrimaryEndpoint) -U $env:CFG_SQLMI_ADMIN_LOGIN -C `
    -i "$PSScriptRoot/../sql/setup.sql" -v DbName="$db" AppPassword="$app" PbiPassword="$pbi"

$count = (Invoke-SqlAdmin "SELECT COUNT(*) FROM SalesLT.Customer" $db).Trim()
Write-Host "    customers: $count"
Write-Host "`nModule 60 complete." -ForegroundColor Green
