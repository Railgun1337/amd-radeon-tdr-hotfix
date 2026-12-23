<#
.SYNOPSIS
    Uninstalls the AMD Radeon TDR Hotfix scheduled tasks and restores the Afterburner profile configs.

.DESCRIPTION
    * Removes the MSIAfterburnerReapply and MSIAfterburner scheduled tasks.
    * Restores the backed-up Afterburner profile configs from %ProgramData%\AfterburnerCap\backup.
    * Deletes %ProgramData%\AfterburnerCap.
    Run as Administrator.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$dataDir = Join-Path $env:ProgramData 'AfterburnerCap'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'This script must be run as Administrator.' -ForegroundColor Red
    exit 1
}

foreach ($name in 'MSIAfterburnerReapply','MSIAfterburner') {
    try {
        Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction Stop
        Write-Host "Removed scheduled task: $name"
    } catch {
        Write-Host "Scheduled task not present: $name"
    }
}

# restore Afterburner configs from backup if possible
$abDir = $null
$cands = @()
if (${env:ProgramFiles(x86)}) { $cands += (Join-Path ${env:ProgramFiles(x86)} 'MSI Afterburner') }
if ($env:ProgramFiles) { $cands += (Join-Path $env:ProgramFiles 'MSI Afterburner') }
foreach ($c in $cands) {
    if ($c -and (Test-Path -LiteralPath (Join-Path $c 'MSIAfterburner.exe'))) { $abDir = $c; break }
}
$backupDir = Join-Path $dataDir 'backup'
if ($abDir -and (Test-Path -LiteralPath $backupDir)) {
    $profilesDir = Join-Path $abDir 'Profiles'
    Get-ChildItem -LiteralPath $backupDir -Filter '*.bak' -File -ErrorAction SilentlyContinue | ForEach-Object {
        $origName = $_.Name -replace '\.bak$', ''
        $dest = Join-Path $profilesDir $origName
        Copy-Item -LiteralPath $_.FullName -Destination $dest -Force
        Write-Host "Restored $origName"
    }
}

if (Test-Path -LiteralPath $dataDir) {
    Remove-Item -LiteralPath $dataDir -Recurse -Force
    Write-Host "Removed $dataDir"
}
Write-Host 'Uninstalled.'
