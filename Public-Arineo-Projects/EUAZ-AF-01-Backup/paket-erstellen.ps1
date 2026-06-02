# Erstellt das fertige Power Automate Import-Paket (ZIP)
# Ausfuehren: Rechtsklick → "Mit PowerShell ausfuehren"

$source  = Join-Path $PSScriptRoot "package-source"
$output  = Join-Path $PSScriptRoot "BA_EUAZ-AF-01_Sicherung_Flow.zip"

if (Test-Path $output) { Remove-Item $output -Force }

Compress-Archive -Path "$source\*" -DestinationPath $output -CompressionLevel Optimal

Write-Host ""
Write-Host "Fertig: $output" -ForegroundColor Green
Write-Host ""
Write-Host "Naechste Schritte:" -ForegroundColor Cyan
Write-Host "  1. make.powerautomate.com oeffnen (Cardbox-Tenant)"
Write-Host "  2. Meine Flows → Importieren → Paket importieren (.zip)"
Write-Host "  3. ZIP-Datei auswaehlen"
Write-Host "  4. Verbindungen anklicken und verbinden:"
Write-Host "     - Azure Resource Manager  → Kunden-Admin-Account"
Write-Host "     - SharePoint              → jens.raasch@arineo.com"
Write-Host "  5. Importieren"
Write-Host "  6. Flow oeffnen → SharePoint-URL eintragen → Speichern"
Write-Host "  7. Manuell testen"
Write-Host ""
Read-Host "Druecke Enter zum Beenden"
