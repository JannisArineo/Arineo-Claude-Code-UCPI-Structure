@echo off
echo.
echo  ============================================================
echo   Azure Firewall Backup - Tools fuer Arineo
echo  ============================================================
echo.
echo  [1] Voraussetzungen testen (READ-ONLY, kein Login noetig)
echo  [2] Konfiguration exportieren (manueller Download)
echo  [3] Infrastruktur einrichten (einmalig pro Kunde)
echo.
set /p auswahl="  Auswahl (1, 2 oder 3): "

if "%auswahl%"=="1" (
    PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Test-AzureFirewallBackupPaths.ps1"
)
if "%auswahl%"=="2" (
    PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Export-AzureFirewallConfig.ps1"
)
if "%auswahl%"=="3" (
    PowerShell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup-FirewallBackupInfrastructure.ps1"
)
pause
