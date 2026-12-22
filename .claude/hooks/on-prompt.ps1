# UserPromptSubmit: ユーザー本人の「承認」だけを承認として記録する。Claude から呼ぶ手段は用意しない。
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../harness/lib.ps1')
try {
    $prompt = "$((Read-HookInput).prompt)".Trim()
    if ($prompt -notmatch '^(?:承認|approve)(?:します)?[。.!！]?(?:\s+(requirements|design|release))?$') { exit 0 }
    $named = $Matches[1]
    $w = Get-ActiveWork
    if (-not $w) { Write-Out '[ハーネス] 承認対象の作業がありません。'; exit 0 }
    $phase = $w.State.phase
    if (-not $script:ApprovalFiles.ContainsKey($phase)) { Write-Out "[ハーネス] 現在の工程 ($phase) に承認は不要です。承認は記録していません。"; exit 0 }
    if ($named -and $named -ne $phase) { Write-Out "[ハーネス] 現在の工程は $phase です。$named の承認は記録していません。"; exit 0 }
    $problems = @(Get-GateProblems $w)
    if ($problems.Count) {
        Write-Out ("[ハーネス] 完了条件を満たしていないため、承認を記録していません。ユーザーに次を伝えてください。`n" + (($problems | ForEach-Object { "- $_" }) -join "`n"))
        exit 0
    }
    Add-Approval $w
    Write-Out "[ハーネス] $($script:PhaseLabels[$phase]) ($phase) の承認を記録しました。/dev の手順で続けてください。"
} catch { Write-Out "[ハーネス] 承認を記録できませんでした: $($_.Exception.Message)" }
exit 0
