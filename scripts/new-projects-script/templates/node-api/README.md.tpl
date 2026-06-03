# {{PROJECT_NAME}}

{{DESCRIPTION}}

## Details

| Feld        | Wert           |
|-------------|----------------|
| Typ         | Node.js API    |
| Kunde       | {{CUSTOMER}}   |
| Workload    | {{WORKLOAD}}   |
| Environment | {{ENVIRONMENT}}|
| Region      | {{REGION}}     |
| Owner       | Arineo GmbH    |
| Erstellt    | {{DATE}}       |

## Entwicklung

```bash
npm install
npm run dev
```

## Build & Start

```bash
npm run build
npm start
```

## Docker

```bash
docker build -t {{PROJECT_NAME}} .
docker run -p 3000:3000 {{PROJECT_NAME}}
```
