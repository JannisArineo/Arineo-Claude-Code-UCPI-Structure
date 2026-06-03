#Requires -Version 5.1
<#
.SYNOPSIS
    {{DESCRIPTION}}
.DESCRIPTION
    Project : {{PROJECT_NAME}}
    Customer: {{CUSTOMER}}
    Env     : {{ENVIRONMENT}}
    Created : {{DATE}}
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory = $false)]
    [string]$ConfigPath = ".\config.json"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Log {
    param([string]$Message, [ValidateSet('INFO','WARN','ERROR')]$Level = 'INFO')
    $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    Write-Host "[$ts] [$Level] $Message"
}

try {
    Write-Log "Starting {{PROJECT_NAME}}"

    # TODO: Implement logic here

    Write-Log "Completed successfully"
}
catch {
    Write-Log $_.Exception.Message -Level ERROR
    exit 1
}
