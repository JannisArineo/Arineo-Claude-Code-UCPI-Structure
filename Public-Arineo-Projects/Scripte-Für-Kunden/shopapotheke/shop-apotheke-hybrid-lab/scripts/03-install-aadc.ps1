#Requires -RunAsAdministrator

$msiPath     = "C:\Temp\AzureADConnect.msi"
$downloadUrl = "https://download.microsoft.com/download/B/0/0/B00291D0-5A83-4DE7-86F5-980BC00DE05A/AzureADConnect.msi"

New-Item -ItemType Directory -Path "C:\Temp" -Force | Out-Null

# [4a/4c] Download
if (Test-Path $msiPath) {
    Write-Host "[4a/4c] Entra Connect MSI bereits vorhanden – Download uebersprungen." -ForegroundColor Gray
} else {
    Write-Host "[4a/4c] Entra Connect herunterladen (~1.2 GB)..." -ForegroundColor Yellow
    Write-Host "        Nutze azcopy fuer parallelen Download..." -ForegroundColor Gray

    $azcopyPath = "C:\Temp\azcopy.exe"
    if (-not (Test-Path $azcopyPath)) {
        Write-Host "        azcopy einmalig herunterladen..." -ForegroundColor Gray
        $azcopyZip = "C:\Temp\azcopy.zip"
        Invoke-WebRequest -Uri "https://aka.ms/downloadazcopy-v10-windows" -OutFile $azcopyZip -UseBasicParsing
        Expand-Archive -Path $azcopyZip -DestinationPath "C:\Temp\azcopy_extracted" -Force
        $exe = Get-ChildItem "C:\Temp\azcopy_extracted" -Recurse -Filter "azcopy.exe" | Select-Object -First 1
        Copy-Item $exe.FullName $azcopyPath
        Remove-Item $azcopyZip, "C:\Temp\azcopy_extracted" -Recurse -Force
    }

    & $azcopyPath copy $downloadUrl $msiPath --check-length=false
    if ($LASTEXITCODE -ne 0) {
        Write-Host "        azcopy fehlgeschlagen – Fallback auf Invoke-WebRequest..." -ForegroundColor Yellow
        Invoke-WebRequest -Uri $downloadUrl -OutFile $msiPath -UseBasicParsing
    }
    Write-Host "[4a/4c] ✓ Download abgeschlossen." -ForegroundColor Green
}

# [4b/4c] Installation
Write-Host "[4b/4c] Entra Connect installieren..." -ForegroundColor Yellow
Write-Host "        Dauer: ca. 3-5 Minuten" -ForegroundColor Gray
$result = Start-Process msiexec.exe -ArgumentList "/i `"$msiPath`" /quiet /norestart" -Wait -PassThru
if ($result.ExitCode -ne 0) {
    Write-Error "[4b/4c] FEHLER: Installation fehlgeschlagen (ExitCode $($result.ExitCode))"
    exit 1
}
Write-Host "[4b/4c] ✓ Installation abgeschlossen." -ForegroundColor Green

# [4c/4c] Dienst prüfen
Write-Host "[4c/4c] Entra Connect Dienst pruefen..." -ForegroundColor Yellow
$svc = Get-Service ADSync -ErrorAction SilentlyContinue
if ($svc) {
    Write-Host "[4c/4c] ✓ Dienst ADSync vorhanden (Status: $($svc.Status))." -ForegroundColor Green
} else {
    Write-Host "[4c/4c] Warnung: Dienst ADSync nicht gefunden – Neustart der VM empfohlen." -ForegroundColor Yellow
}
