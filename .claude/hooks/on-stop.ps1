# Stop: ユーザーの番なら何をすればよいかを表示し、AI の番なら続行させる。
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../harness/lib.ps1')
try {
    [void](Read-HookInput)
    $w = Get-ActiveWork
    if (-not $w -or $w.State.phase -eq 'done') { exit 0 }
    $n = Get-NextAction $w
    if ($n.Who -eq 'you') { Write-Out (@{ systemMessage = "【あなたの番です】$($n.Text)" } | ConvertTo-Json -Compress); exit 0 }
    # 要件確認は質問への回答待ちがあるため、自動続行の対象にしない
    if ($w.State.phase -eq 'requirements' -or -not (Get-Policy).autoContinue) { exit 0 }

    # 前回止めたときから何も進んでいなければ、そのまま終わらせる (裏で動くエージェントの待機、無限ループの防止)
    $mark = Join-Path $script:Root '.harness/last-stop'
    $sig = "$($w.Id) $(Get-FileHash -LiteralPath (Join-Path $w.Dir 'state.json') | ForEach-Object { $_.Hash }) $(Get-Fingerprint)"
    if ((Test-Path $mark) -and (Read-Text $mark) -eq $sig) {
        Write-Out (@{ systemMessage = "【AI の作業中】$($script:PhaseLabels[$w.State.phase]): 操作は不要です。エージェントの完了後に再開します。しばらく動きがなければ /dev と入力してください。" } | ConvertTo-Json -Compress)
        exit 0
    }
    Write-Text $mark $sig
    Write-Out (@{ decision = 'block'; reason = "[ハーネス] まだ AI の担当です。次にすること: $($n.Text)。サブエージェントの完了を待っているだけなら、そのまま終えてください。ユーザーの判断が必要なら harness.ps1 pause -Note <決めてほしいこと> を実行してください。" } | ConvertTo-Json -Compress)
} catch { Write-Err "[ハーネス] on-stop: $($_.Exception.Message)"; exit 1 }
exit 0
