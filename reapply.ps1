# AMD Radeon TDR Hotfix - re-apply payload.
# Runs from a scheduled task when a GPU hang / TDR event is logged:
# restarts MSI Afterburner so its [Startup] profile (your clock cap) is applied again.

$here = $PSScriptRoot
$log = Join-Path $here 'reapply.log'
function L($m) { "$(Get-Date -Format 'u') $m" | Out-File -LiteralPath $log -Append -Encoding utf8 }

# debounce: several WER events fire per GPU hang - skip if we ran in the last 60 s
try {
    if (Test-Path -LiteralPath $log) {
        $age = ((Get-Date) - (Get-Item -LiteralPath $log).LastWriteTime).TotalSeconds
        if ($age -lt 60) { exit 0 }
    }
} catch {}

L 'reapply triggered'
try {
    $ab = ''
    $cfg = Join-Path $here 'config.txt'
    if (Test-Path -LiteralPath $cfg) { $ab = (Get-Content -LiteralPath $cfg -TotalCount 1).Trim() }
    if (-not $ab -or -not (Test-Path -LiteralPath $ab)) {
        $ab = Join-Path ${env:ProgramFiles(x86)} 'MSI Afterburner\MSIAfterburner.exe'
    }
    if (-not (Test-Path -LiteralPath $ab)) { throw "Afterburner exe not found: $ab" }

    Start-Sleep -Seconds 2
    $p = Get-Process -Name MSIAfterburner -ErrorAction SilentlyContinue
    if ($p) {
        L "stopping Afterburner pid=$($p.Id -join ',')"
        $p | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
    }
    Start-Process -FilePath $ab -ArgumentList '/s'
    Start-Sleep -Seconds 5
    $q = Get-Process -Name MSIAfterburner -ErrorAction SilentlyContinue
    if ($q) { L "Afterburner restarted pid=$($q.Id -join ',')" } else { L 'ERROR: Afterburner not running after restart' }
} catch {
    L "ERROR: $($_.Exception.Message)"
}
