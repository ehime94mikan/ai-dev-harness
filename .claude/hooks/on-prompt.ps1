# UserPromptSubmit: ユーザーの「承認」を記録し、判断待ちを解除する。
# このフックはサブエージェントの報告でも起動するため、「承認」の一言だけの入力に限って承認とみなす。
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../harness/lib.ps1')
try {
    $prompt = "$((Read-HookInput).prompt)".Trim()
    Enter-Lock
    $w = Get-ActiveWork
    $isApproval = $prompt -match '^(?:承認|approve)(?:します)?[。.!！]?(?:\s+(requirements|design|build|release))?$'
    $named = if ($isApproval) { $Matches[1] }
    if (-not $w) { if ($isApproval) { Write-Out '[ハーネス] 承認対象の作業がありません。' }; exit 0 }
    $phase = $w.State.phase

    # 人の発言があれば、判断待ちと差戻し回数の上限を解除する (自動通知は < か [ で始まる)
    if ($phase -ne 'done' -and $prompt -and $prompt -notmatch '^[<\[]' -and (Get-NextAction $w).Who -eq 'you') {
        $max = [int](Get-Policy).maxRejects
        $over = $max -and [int]$w.State.rejects.$phase -ge $max
        if ($w.State.paused -or $over) {
            Set-Prop $w.State 'paused' $null
            if ($over) { Set-Prop $w.State.rejects $phase 0 }
            Save-Work $w 'resume by user'
            Write-Out '[ハーネス] ユーザーの返答を受け、判断待ちを解除しました。返答に従って続けてください。'
        }
    }
    if (-not $isApproval) { exit 0 }

    if (@(Get-Approvers $phase) -notcontains 'human') { Write-Out "[ハーネス] $($script:PhaseLabels[$phase])は AI が審査する工程です。ユーザーの承認は不要なため記録していません。/dev の手順で続けてください。"; exit 0 }
    if ($named -and $named -ne $phase) { Write-Out "[ハーネス] 現在の工程は $phase です。$named の承認は記録していません。"; exit 0 }
    $problems = @(Get-GateProblems $w)
    if ($problems.Count) {
        Write-Out ("[ハーネス] 完了条件を満たしていないため、承認を記録していません。ユーザーに次を伝えてください。`n" + (($problems | ForEach-Object { "- $_" }) -join "`n"))
        exit 0
    }
    $waiting = @(Get-MissingApprovals $w $phase | Where-Object { $_.Role -ne "human" })
    if ($waiting.Count) {
        Write-Out "[ハーネス] AI の審査 ($(($waiting | ForEach-Object { $_.Role }) -join ", ")) が済んでいないため、承認を記録していません。審査を終えてから、所見を添えて改めて承認を求めてください。"
        exit 0
    }
    Add-Approval $w 'human' 'approve' ''
    Write-Out "[ハーネス] $($script:PhaseLabels[$phase]) ($phase) のユーザー承認を記録しました。/dev の手順で、次にユーザーの判断が必要になるまで止まらずに続けてください。"
} catch { Write-Out "[ハーネス] 承認を処理できませんでした: $($_.Exception.Message)" }
exit 0
