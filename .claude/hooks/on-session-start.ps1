# SessionStart: 現在地と直近の経緯を文脈に入れ、どのセッションからでも再開できるようにする。
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../harness/lib.ps1')
try {
    $w = Get-ActiveWork
    if (-not $w) {
        $open = @(Get-AllWorks | Where-Object { $_.State.phase -ne 'done' })
        if ($open.Count) { Write-Out ("[ハーネス] 進行中の作業が複数あります: " + (($open | ForEach-Object { $_.Id }) -join ', ') + "。harness.ps1 switch <id> で選択します。") }
        else { Write-Out '[ハーネス] 進行中の作業はありません。/dev <要件ファイル> で開始します。' }
        exit 0
    }
    $out = "[ハーネス] 現在の状態`n" + (Get-StatusText $w)
    if ($w.State.phase -ne 'done') {
        $p = Join-Path $w.Dir 'progress.md'
        if (Test-Path -LiteralPath $p) { $out += "`n`n[progress.md の末尾]`n" + ((@((Read-Text $p) -split "`r?`n") | Select-Object -Last 25) -join "`n") }
        $log = @(Invoke-Git @('log', '--oneline', '-8'))
        if ($log.Count) { $out += "`n`n[直近のコミット]`n" + ($log -join "`n") }
        $out += "`n`n続きは /dev で再開します。"
    }
    Write-Out $out
} catch { Write-Out "[ハーネス] 状態を読めませんでした: $($_.Exception.Message)" }
exit 0
