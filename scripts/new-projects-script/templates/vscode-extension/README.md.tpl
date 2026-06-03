# {{PROJECT_NAME}}

{{DESCRIPTION}}

## Details

| Feld        | Wert               |
|-------------|--------------------|
| Typ         | VS Code Extension  |
| Kunde       | {{CUSTOMER}}       |
| Workload    | {{WORKLOAD}}       |
| Environment | {{ENVIRONMENT}}    |
| Owner       | Arineo GmbH        |
| Erstellt    | {{DATE}}           |

## Setup

```bash
npm install
npm run compile
```

## Paketieren & Installieren

```bash
npm run package
code --install-extension {{PROJECT_NAME}}-0.1.0.vsix
```
