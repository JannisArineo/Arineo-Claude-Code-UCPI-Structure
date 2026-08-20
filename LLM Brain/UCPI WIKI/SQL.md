## SQL – Team Knowledge Base

## T-SQL Basic Patterns

### Pagination (OFFSET / FETCH)
```sql
SELECT Id, Name, CreatedOn
FROM dbo.Accounts
ORDER BY CreatedOn DESC
OFFSET 0 ROWS FETCH NEXT 50 ROWS ONLY;
```

### Checking Soft Delete
```sql
-- Dynamics 365: statecode 0 = active, 1 = inactive
SELECT accountid, name
FROM AccountBase
WHERE statecode = 0 AND DeletionStateCode = 0;
```

### Upsert Pattern (MERGE)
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

### FetchXML – Basic Structure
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

### OData Filter (Power Automate / API)
```
/api/data/v9.2/accounts?$select=accountid,name&$filter=statecode eq 0&$orderby=name asc&$top=50
```

### Linked Entities (link-entity)
```xml
<link-entity name="contact" from="parentcustomerid" to="accountid" link-type="inner">
  <attribute name="fullname" />
  <attribute name="emailaddress1" />
</link-entity>
```

---

## Azure SQL

### Connection String (ADO.NET)
```
Server=tcp:<server>.database.windows.net,1433;
Initial Catalog=<db>;
Authentication=Active Directory Default;
Encrypt=True;
TrustServerCertificate=False;
```

### Index Analysis (Missing Indexes)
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

### Identifying Long-Running Queries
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

### Connecting with Managed Identity
```powershell
$accessToken = (Get-AzAccessToken -ResourceUrl "https://database.windows.net/").Token
$conn = New-Object System.Data.SqlClient.SqlConnection
$conn.ConnectionString = "Server=tcp:<server>.database.windows.net,1433;Initial Catalog=<db>;Encrypt=True;"
$conn.AccessToken = $accessToken
$conn.Open()
```

---

## Notes
- Dynamics 365 tables in SQL are only reachable via the **TDS endpoint** (read-only), not directly writable
- Azure SQL prefers **Managed Identity** over SQL passwords (security rule)
- FetchXML limit: max. 5000 rows per request – use `paging-cookie` for larger result sets
