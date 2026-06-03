# {{PROJECT_NAME}}

{{DESCRIPTION}}

## Details

| Feld        | Wert              |
|-------------|-------------------|
| Typ         | Azure Function    |
| Kunde       | {{CUSTOMER}}      |
| Workload    | {{WORKLOAD}}      |
| Environment | {{ENVIRONMENT}}   |
| Region      | {{REGION}}        |
| Instanz     | {{INSTANCE}}      |
| Owner       | Arineo GmbH       |
| Erstellt    | {{DATE}}          |

## Lokale Entwicklung

```bash
npm install
func start
```

## Deployment

```bash
func azure functionapp publish {{PROJECT_NAME}}
```
