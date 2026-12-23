<#
.SYNOPSIS
    Installs the AMD Radeon TDR Hotfix: keeps an MSI Afterburner clock cap applied
    at logon and re-applies it after GPU hang / TDR events.

.DESCRIPTION
    * Copies the chosen Afterburner profile block ([ProfileN]) into [Startup]
      in every AMD GPU Afterburner profile file (VEN_1002*.cfg).
    * Installs reapply.ps1 into %ProgramData%\AfterburnerCap.
    * Creates two scheduled tasks:
        MSIAfterburner          - at logon, runs Afterburner silently (/s)
        MSIAfterburnerReapply   - on GPU-hang event log entries (WER watchdog
                                  live dump 1001/1002, Display TDR 4101):
                                  restarts Afterburner so [Startup] re-applies.
    Run as Administrator.

.PARAMETER ProfileSlot
    Afterburner profile slot that contains your stable clock cap (1-5). Default 3.

.PARAMETER AfterburnerDir
    MSI Afterburner install directory. Auto-detected when omitted.

.PARAMETER SkipApply
    Do not start Afterburner at the end of installation.
#>
[CmdletBinding()]
param(
    [ValidateRange(1,5)][int]$ProfileSlot = 3,
    [string]$AfterburnerDir = '',
    [switch]$SkipApply
)

$ErrorActionPreference = 'Stop'
$dataDir = Join-Path $env:ProgramData 'AfterburnerCap'

# --- must be admin ---
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'This script must be run as Administrator (use install.cmd, or right-click -> Run as administrator).' -ForegroundColor Red
    exit 1
}

New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
try { Start-Transcript -Path (Join-Path $dataDir 'install.log') -Force | Out-Null } catch {}

# --- locate MSI Afterburner ---
if (-not $AfterburnerDir) {
    $cand = @()
    $proc = Get-Process -Name MSIAfterburner -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($proc -and $proc.Path) { $cand += (Split-Path -Parent $proc.Path) }
    if (${env:ProgramFiles(x86)}) { $cand += (Join-Path ${env:ProgramFiles(x86)} 'MSI Afterburner') }
    if ($env:ProgramFiles) { $cand += (Join-Path $env:ProgramFiles 'MSI Afterburner') }
    foreach ($c in $cand) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c 'MSIAfterburner.exe'))) { $AfterburnerDir = $c; break }
    }
}
$abExe = ''
if ($AfterburnerDir) { $abExe = Join-Path $AfterburnerDir 'MSIAfterburner.exe' }
if (-not $abExe -or -not (Test-Path -LiteralPath $abExe)) {
    throw 'MSI Afterburner not found. Install it first, or pass -AfterburnerDir "C:\path\to\MSI Afterburner".'
}
$profilesDir = Join-Path $AfterburnerDir 'Profiles'
if (-not (Test-Path -LiteralPath $profilesDir)) { throw "Afterburner Profiles folder not found: $profilesDir" }
Write-Host "Afterburner: $abExe"

# --- 1) copy [ProfileN] block into [Startup] for every AMD GPU profile cfg ---
$slotHeader = "[Profile$ProfileSlot]"
$cfgs = @(Get-ChildItem -LiteralPath $profilesDir -Filter 'VEN_1002*.cfg' -File -ErrorAction SilentlyContinue)
if ($cfgs.Count -eq 0) {
    throw "No AMD GPU profile file (VEN_1002*.cfg) found in $profilesDir. Run Afterburner once, save your cap to Profile $ProfileSlot, then rerun this installer."
}
$backupDir = Join-Path $dataDir 'backup'
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null

foreach ($cfg in $cfgs) {
    $lines = [IO.File]::ReadAllLines($cfg.FullName)
    $sIdx = -1; $pIdx = -1
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $t = $lines[$i].Trim()
        if ($t -eq '[Startup]') { $sIdx = $i }
        if ($t -eq $slotHeader) { $pIdx = $i }
    }
    if ($pIdx -lt 0) {
        Write-Warning "$($cfg.Name): section $slotHeader not found. Create your cap profile in Afterburner and save it to slot $ProfileSlot first. Skipped."
        continue
    }
    if ($sIdx -lt 0) { Write-Warning "$($cfg.Name): [Startup] section not found. Skipped."; continue }

    $sNext = $lines.Length
    for ($i = $sIdx + 1; $i -lt $lines.Length; $i++) { if ($lines[$i].StartsWith('[')) { $sNext = $i; break } }
    $pNext = $lines.Length
    for ($i = $pIdx + 1; $i -lt $lines.Length; $i++) { if ($lines[$i].StartsWith('[')) { $pNext = $i; break } }

    Copy-Item -LiteralPath $cfg.FullName -Destination (Join-Path $backupDir ($cfg.Name + '.bak')) -Force

    $coreLine = $lines[$pIdx..($pNext - 1)] | Where-Object { $_ -like 'CoreClk=*' } | Select-Object -First 1
    $capMHz = ''
    if ($coreLine -match 'CoreClk=(\d+)') { $capMHz = [math]::Round([double]$Matches[1] / 1000, 0) }

    $new = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $sIdx; $i++) { $new.Add($lines[$i]) }
    $new.Add($lines[$sIdx])
    for ($i = $pIdx + 1; $i -lt $pNext; $i++) { $new.Add($lines[$i]) }
    for ($i = $sNext; $i -lt $lines.Length; $i++) { $new.Add($lines[$i]) }

    [IO.File]::WriteAllLines($cfg.FullName, $new.ToArray(), [Text.Encoding]::Default)
    Write-Host "  $($cfg.Name): [Startup] <- $slotHeader (CoreClk=$capMHz MHz)"
}

# --- 2) install reapply.ps1 + config ---
$reapplySrc = Join-Path $PSScriptRoot 'reapply.ps1'
if (-not (Test-Path -LiteralPath $reapplySrc)) { throw "reapply.ps1 not found next to this script: $reapplySrc" }
$reapplyDst = Join-Path $dataDir 'reapply.ps1'
Copy-Item -LiteralPath $reapplySrc -Destination $reapplyDst -Force
Set-Content -LiteralPath (Join-Path $dataDir 'config.txt') -Value $abExe -Encoding ASCII -Force
Write-Host "Installed $reapplyDst"

$me = $identity.Name   # DOMAIN\User of the elevated user

# --- 3) scheduled task: logon ---
$aLogon = New-ScheduledTaskAction -Execute $abExe -Argument '/s'
$tLogon = New-ScheduledTaskTrigger -AtLogOn -User $me
$pLogon = New-ScheduledTaskPrincipal -UserId $me -LogonType Interactive -RunLevel Highest
$sLogon = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName 'MSIAfterburner' -Action $aLogon -Trigger $tLogon -Principal $pLogon -Settings $sLogon -Force | Out-Null
Write-Host 'Registered task: MSIAfterburner (at logon)'

# --- 4) scheduled task: re-apply on GPU hang events ---
$psArgs = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $reapplyDst + '"'
$xml = @"
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>AMD Radeon TDR Hotfix: re-apply the MSI Afterburner clock cap after GPU reset events</Description>
  </RegistrationInfo>
  <Triggers>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Delay>PT10S</Delay>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="Microsoft-Windows-WerKernel/Operational"&gt;&lt;Select Path="Microsoft-Windows-WerKernel/Operational"&gt;*[System[(EventID=1001 or EventID=1002)]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
    </EventTrigger>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Delay>PT10S</Delay>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[(Provider[@Name='Display']) and EventID=4101]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
    </EventTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$me</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell.exe</Command>
      <Arguments>$psArgs</Arguments>
    </Exec>
  </Actions>
</Task>
"@
Register-ScheduledTask -TaskName 'MSIAfterburnerReapply' -Xml $xml -Force | Out-Null
Write-Host 'Registered task: MSIAfterburnerReapply (on GPU-hang events)'

# --- 5) apply now ---
if (-not $SkipApply) {
    Get-Process -Name MSIAfterburner -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    Start-Process -FilePath $abExe -ArgumentList '/s'
    Start-Sleep -Seconds 3
    $p = Get-Process -Name MSIAfterburner -ErrorAction SilentlyContinue
    if ($p) { Write-Host "Afterburner started (pid $($p.Id)). Cap is now active." } else { Write-Warning 'Afterburner did not stay running - start it manually.' }
}

Write-Host ''
Write-Host 'Installed. Remember to set Adrenalin: Performance -> Tuning -> Tuning Control -> Default.' -ForegroundColor Cyan
Write-Host "Re-apply log: $dataDir\reapply.log"
try { Stop-Transcript | Out-Null } catch {}
