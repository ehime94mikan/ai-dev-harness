# SubagentStop: implementer が commands.check の失敗を残して終わろうとしたら、同じ状態につき一度だけ差し戻す。
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../harness/lib.ps1')
try {
    if ((Read-HookInput).agent_type -ne 'implementer') { exit 0 }
    $w = Get-ActiveWork
    if (-not $w -or $w.State.phase -ne 'build') { exit 0 }
    $check = (Get-Config).commands.check
    if (-not $check) { exit 0 }
    $fp = Get-Fingerprint
    if ($w.State.verify.ok -and $w.State.verify.fingerprint -eq $fp) { exit 0 }
    $mark = Join-Path $script:Root '.harness/last-check'
    if ((Test-Path $mark) -and (Read-Text $mark) -eq $fp) { exit 0 }
    $ErrorActionPreference = 'Continue'
    Push-Location $script:Root
    $out = if ($env:OS -eq 'Windows_NT') { & cmd.exe /d /c "$check 2>&1" } else { & sh -c "$check 2>&1" }
    $code = $LASTEXITCODE
    Pop-Location
    if ($code -ne 0) {
        Write-Text $mark $fp
        Write-Err ("[ハーネス] commands.check が失敗しています。直すか、直せない理由を報告に含めて終了してください。`n" + ((@($out) | Select-Object -Last 30) -join "`n"))
        exit 2
    }
} catch { Write-Err "[ハーネス] on-implementer-stop: $($_.Exception.Message)"; exit 1 }
exit 0
