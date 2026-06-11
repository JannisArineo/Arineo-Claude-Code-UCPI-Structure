# SQL – Team-Wissensbasis

## T-SQL Grundmuster

### Paginierung (OFFSET / FETCH)
```sql
SELECT Id, Name, CreatedOn
FROM dbo.Accounts
ORDER BY CreatedOn DESC
OFFSET 0 ROWS FETCH NEXT 50 ROWS ONLY;
```

### Soft Delete prüfen
```sql
-- Dynamics 365: statecode 0 = aktiv, 1 = inaktiv
SELECT accountid, name
FROM AccountBase
WHERE statecode = 0 AND DeletionStateCode = 0;
```

### Upsert-Muster (MERGE)
```sql
MERGE TargetTable AS target
USING SourceTable AS source
  ON target.Id = source.Id
WHEN MATCHED THEN
  UPDATE SET target.Name = source.Name, target.ModifiedOn = GETUTCDATE()
WHEN NOT MATCHED THEN
  INSERT (Id, Name, CreatedOn) VALUES (source.Id, source.Name, GETUTCDATE());
```

---

## Dynamics 365 / Dataverse

### FetchXML – Grundstruktur
```xml
<fetch version="1.0" output-format="xml-platform" mapping="logical" distinct="false">
  <entity name="account">
    <attribute name="accountid" />
    <attribute name="name" />
    <attribute name="statecode" />
    <filter type="and">
      <condition attribute="statecode" operator="eq" value="0" />
    </filter>
    <order attribute="name" descending="false" />
  </entity>
</fetch>
```

### OData-Filter (Power Automate / API)
```
/api/data/v9.2/accounts?$select=accountid,name&$filter=statecode eq 0&$orderby=name asc&$top=50
```

### Verknüpfte Entitäten (link-entity)
```xml
<link-entity name="contact" from="parentcustomerid" to="accountid" link-type="inner">
  <attribute name="fullname" />
  <attribute name="emailaddress1" />
</link-entity>
```

---

## Azure SQL

### Verbindungsstring (ADO.NET)
```
Server=tcp:<server>.database.windows.net,1433;
Initial Catalog=<db>;
Authentication=Active Directory Default;
Encrypt=True;
TrustServerCertificate=False;
```

### Index-Analyse (fehlende Indizes)
```sql
SELECT
  migs.avg_total_user_cost * migs.avg_user_impact * (migs.user_seeks + migs.user_scans) AS improvement_measure,
  mid.statement AS table_name,
  mid.equality_columns,
  mid.inequality_columns,
  mid.included_columns
FROM sys.dm_db_missing_index_groups mig
JOIN sys.dm_db_missing_index_group_stats migs ON mig.index_group_handle = migs.group_handle
JOIN sys.dm_db_missing_index_details mid ON mig.index_handle = mid.index_handle
ORDER BY improvement_measure DESC;
```

### Langläufer identifizieren
```sql
SELECT
  r.session_id,
  r.status,
  r.start_time,
  DATEDIFF(SECOND, r.start_time, GETDATE()) AS duration_sec,
  t.text AS query_text
FROM sys.dm_exec_requests r
CROSS APPLY sys.dm_exec_sql_text(r.sql_handle) t
WHERE r.status = 'running'
ORDER BY duration_sec DESC;
```

---

## PowerShell – Azure SQL

### Verbindung mit Managed Identity
```powershell
$accessToken = (Get-AzAccessToken -ResourceUrl "https://database.windows.net/").Token
$conn = New-Object System.Data.SqlClient.SqlConnection
$conn.ConnectionString = "Server=tcp:<server>.database.windows.net,1433;Initial Catalog=<db>;Encrypt=True;"
$conn.AccessToken = $accessToken
$conn.Open()
```

---

## Hinweise
- Dynamics 365 Tabellen in SQL sind nur über **TDS-Endpoint** (read-only) erreichbar, nicht direkt schreibbar
- Azure SQL bevorzugt **Managed Identity** gegenüber SQL-Passwörtern (Security-Regel)
- FetchXML-Limit: max. 5000 Zeilen pro Request – bei größeren Mengen `paging-cookie` nutzen
