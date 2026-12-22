# Stop: 実装中にコードを変えたまま check が失敗していたら、一度だけ差し戻す。
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../harness/lib.ps1')
try {
    if ((Read-HookInput).stop_hook_active) { exit 0 }
    $w = Get-ActiveWork
    if (-not $w -or $w.State.phase -ne 'build') { exit 0 }
    $check = (Get-Config).commands.check
    if (-not $check) { exit 0 }
    if ($w.State.verify.ok -and $w.State.verify.fingerprint -eq (Get-Fingerprint)) { exit 0 }
    $ErrorActionPreference = 'Continue'
    Push-Location $script:Root
    $out = if ($env:OS -eq 'Windows_NT') { & cmd.exe /d /c "$check 2>&1" } else { & sh -c "$check 2>&1" }
    $code = $LASTEXITCODE
    Pop-Location
    if ($code -ne 0) {
        Write-Err ("[ハーネス] commands.check が失敗しています。直すか、直せない理由を progress.md に残してから終了してください。`n" + ((@($out) | Select-Object -Last 30) -join "`n"))
        exit 2
    }
} catch { Write-Err "[ハーネス] on-stop: $($_.Exception.Message)"; exit 1 }
exit 0
