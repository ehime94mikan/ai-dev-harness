# 開発ハーネスのコマンド。使い方: harness.ps1 help
param(
    [Parameter(Position = 0)][string]$Command = 'status',
    [Parameter(Position = 1)][string]$Arg1,
    [Parameter(Position = 2)][string]$Arg2,
    [string]$Title,
    [string]$Evidence,
    [string]$Note
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib.ps1')

function Get-RequiredWork {
    $w = Get-ActiveWork
    if (-not $w) { throw '対象の作業がありません。start で開始するか、list と switch で選んでください。' }
    $w
}
function Invoke-Step([string]$Name, [string]$CommandLine) {
    Write-Out "--- $Name : $CommandLine"
    $ErrorActionPreference = 'Continue'
    Push-Location $script:Root
    try {
        if ($env:OS -eq 'Windows_NT') { & cmd.exe /d /c $CommandLine | Out-Host } else { & sh -c $CommandLine | Out-Host }
        $script:StepOk = ($LASTEXITCODE -eq 0)
    } finally { Pop-Location }
    Write-Out ("--- $Name : " + $(if ($script:StepOk) { 'OK' } else { "失敗 (終了コード $LASTEXITCODE)" }))
}

try {
    if ($Command -in "start", "advance", "reopen", "feature", "approve", "reject", "pause", "resume") { Enter-Lock }
    switch ($Command) {
        'help' {
            Write-Out @'
harness.ps1 <コマンド>
  doctor                          環境と設定を点検
  start <要件ファイル> [-Title x]  要件から新しい作業を開始
  status                          現在の工程と残りを表示
  list / switch <id>              作業の一覧 / 切替
  gate                            現在工程の完了条件を検査
  advance                         完了条件と承認を確認して次の工程へ
  reopen <工程> -Note <理由>       前の工程へ戻す (以降の承認は無効)
  verify                          check / test / e2e を実行して結果を記録
  feature built <id>              実装済みにする
  feature pass <id> -Evidence x   合格にする (evaluator 専用)
  feature fail <id> -Note x       不合格にする (evaluator 専用)
  approve <役割> -Evidence x       承認する (その役割のサブエージェント専用)
  reject <役割> -Note x            差し戻す (同上)
  pause -Note <決めてほしいこと>   ユーザーの判断待ちにする (次の発言で解除)
  resume                          判断待ちを解除
  deploy                          出荷承認後に commands.deploy を実行
ユーザーの承認はコマンドではなく、チャットで「承認」と入力して行う。承認者の割当ては harness/policy.json。
'@
        }
        'doctor' {
            $bad = 0
            if (Get-Command git -ErrorAction SilentlyContinue) { Write-Out 'OK   git' } else { Write-Out 'NG   git が見つかりません'; $bad++ }
            if ("$(Invoke-Git @('rev-parse', '--is-inside-work-tree'))" -eq 'true') { Write-Out 'OK   Git リポジトリ' } else { Write-Out '情報 Git リポジトリではありません (start 時に作成します)' }
            if ("$(Invoke-Git @('config', 'user.email'))") { Write-Out 'OK   git user.name / user.email' } else { Write-Out 'NG   git の user.name / user.email が未設定です (コミットできません)'; $bad++ }
            $ps1 = @(Get-ChildItem (Join-Path $script:Root 'harness'), (Join-Path $script:Root '.claude/hooks') -Filter *.ps1)
            foreach ($f in $ps1) {
                $b = [IO.File]::ReadAllBytes($f.FullName)
                if (-not ($b.Length -gt 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)) { Write-Out "NG   $($f.Name) が BOM 付き UTF-8 ではありません (日本語が壊れます)"; $bad++ }
            }
            [void](Read-Text (Join-Path $script:Root '.claude/settings.json') | ConvertFrom-Json)
            Write-Out 'OK   .claude/settings.json'
            foreach ($r in @((Get-Policy).approvals.PSObject.Properties | ForEach-Object { $_.Value } | Sort-Object -Unique)) {
                if ($r -ne "human" -and -not (Test-Path (Join-Path $script:Root ".claude/agents/$r.md"))) { Write-Out "NG   承認者 $r のエージェント定義がありません"; $bad++ }
            }
            Write-Out "OK   harness/policy.json"
            $c = (Get-Config).commands
            foreach ($n in 'setup', 'start', 'check', 'test', 'e2e', 'deploy') {
                if ($c.$n) { Write-Out "OK   commands.$n = $($c.$n)" } else { Write-Out "情報 commands.$n は未設定" }
            }
            if ($bad) { throw "$bad 件の問題があります。" }
        }
        'start' {
            if (-not $Arg1) { throw '要件ファイルを指定してください。例: start requirements/my-request.md' }
            $src = if ([IO.Path]::IsPathRooted($Arg1)) { $Arg1 } else { Join-Path $script:Root $Arg1 }
            if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { throw "要件ファイルがありません: $Arg1" }
            if ([IO.Path]::GetExtension($src) -notin '.md', '.txt') { throw '要件ファイルは .md か .txt にしてください (Word / PDF / Excel は先に Markdown へ変換)。' }
            if ("$(Invoke-Git @('rev-parse', '--is-inside-work-tree'))" -ne 'true') {
                [void](Invoke-Git @('init', '-b', 'main')); Write-Out 'Git リポジトリを作成しました。'
            }
            $base = [IO.Path]::GetFileNameWithoutExtension($src)
            if (-not $Title) { $Title = $base }
            $slug = ($base.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
            if (-not $slug) { $slug = 'work' }
            $id = (Get-Date).ToString('yyyyMMdd') + "-$slug"; $n = 2; $first = $id
            while (Test-Path (Join-Path (Get-WorkRoot) $id)) { $id = "$first-$n"; $n++ }
            $dir = Join-Path (Get-WorkRoot) $id
            [void](New-Item -ItemType Directory -Force $dir)
            Copy-Item -LiteralPath $src (Join-Path $dir 'source.md')
            foreach ($t in "analysis.md", "requirements.md", "progress.md") { Copy-Item (Join-Path $script:Root "harness/templates/$t") $dir }
            $state = [pscustomobject]@{
                id = $id; title = $Title; source = $Arg1; phase = 'requirements'
                approvals = [pscustomobject]@{}; features = [pscustomobject]@{}; verify = $null; history = @()
            }
            $w = [pscustomobject]@{ Id = $id; Dir = $dir; State = $state }
            Save-Work $w "start $Arg1"
            Set-ActiveWork $id
            Write-Out (Get-StatusText $w)
        }
        'status' {
            $w = Get-ActiveWork
            if ($w) { Write-Out (Get-StatusText $w) }
            else { Write-Out '選択中の作業はありません。要件ファイルを requirements/ に置き、/dev <ファイル> で開始します。' }
        }
        'list' {
            $active = Get-ActiveWork
            foreach ($w in (Get-AllWorks)) {
                $m = if ($active -and $active.Id -eq $w.Id) { '*' } else { ' ' }
                Write-Out "$m $($w.Id)  [$($w.State.phase)]  $($w.State.title)"
            }
        }
        'switch' {
            if (-not $Arg1) { throw '作業 id を指定してください (list で確認)。' }
            $w = Get-Work $Arg1
            if (-not $w) { throw "作業がありません: $Arg1" }
            Set-ActiveWork $Arg1
            Write-Out (Get-StatusText $w)
        }
        'gate' {
            $w = Get-RequiredWork
            $p = @(Get-GateProblems $w)
            if ($p.Count) { Write-Out ("NG $($w.State.phase)`n" + (($p | ForEach-Object { "- $_" }) -join "`n")); exit 1 }
            Write-Out "OK $($w.State.phase) の完了条件を満たしています。"
        }
        'advance' {
            $w = Get-RequiredWork
            $phase = $w.State.phase
            if ($phase -eq 'done') { throw 'この作業は完了しています。' }
            $p = @(Get-GateProblems $w)
            if ($p.Count) { throw ("完了条件を満たしていません。`n" + (($p | ForEach-Object { "- $_" }) -join "`n")) }
            $m = @(Get-MissingApprovals $w $phase)
            if ($m.Count) { throw ("承認がそろっていません: " + (($m | ForEach-Object { "$($_.Role) ($($_.Status))" }) -join ", ")) }
            $next = $script:Phases[[array]::IndexOf($script:Phases, $phase) + 1]
            Set-Prop $w.State "reopenReason" $null
            $w.State.phase = $next
            $templates = @{ design = @('design.md', 'test-plan.md', 'features.json'); verify = @('evaluation.md'); release = @('release.md') }[$next]
            foreach ($t in $templates) {
                $dst = Join-Path $w.Dir $t
                if (-not (Test-Path -LiteralPath $dst)) { Copy-Item (Join-Path $script:Root "harness/templates/$t") $dst }
            }
            Save-Work $w "advance $phase -> $next"
            Write-Out (Get-StatusText $w)
        }
        'reopen' {
            $w = Get-RequiredWork
            $to = [array]::IndexOf($script:Phases, $Arg1); $now = [array]::IndexOf($script:Phases, $w.State.phase)
            if ($to -lt 0 -or $to -ge $now) { throw "戻り先は現在 ($($w.State.phase)) より前の工程にしてください。" }
            if ($w.State.phase -eq 'done') { throw '完了した作業は戻せません。変更は新しい要件として start してください。' }
            if (-not $Note) { throw '-Note で理由を指定してください。' }
            foreach ($p in $script:Phases[$to..$now]) { $w.State.approvals.PSObject.Properties.Remove($p) }
            if ($w.State.rejects) { foreach ($p in $script:Phases[($to + 1)..$now]) { $w.State.rejects.PSObject.Properties.Remove($p) } }
            if ($to -lt 2) {
                # 要件・設計が変わるので、実装済み / 合格の記録はすべて無効
                $w.State.features = [pscustomobject]@{}; $w.State.verify = $null
            } else {
                foreach ($f in $w.State.features.PSObject.Properties) { Set-Prop $f.Value 'passes' $false }
            }
            # 同じ工程への手戻りも差戻しとして数え、繰り返すときはユーザーの判断を仰ぐ
            if (-not $w.State.rejects) { Set-Prop $w.State "rejects" ([pscustomobject]@{}) }
            Set-Prop $w.State.rejects $Arg1 (1 + [int]$w.State.rejects.$Arg1)
            Set-Prop $w.State "reopenReason" $Note
            $w.State.phase = $Arg1
            Save-Work $w "reopen $Arg1 : $Note"
            Write-Out (Get-StatusText $w)
        }
        'verify' {
            $w = Get-RequiredWork
            $c = (Get-Config).commands
            if (-not $c.test) { throw 'harness/config.json の commands.test が未設定です。設計書の検証コマンドを設定してください。' }
            $before = Get-Fingerprint
            $ok = $true
            foreach ($n in 'check', 'test', 'e2e') {
                if (-not $c.$n) { continue }
                Invoke-Step $n $c.$n
                if (-not $script:StepOk) { $ok = $false; break }
            }
            $after = Get-Fingerprint
            if ($before -ne $after) { Write-Out '注意: 検証コマンドがファイルを変更しました。生成物なら .gitignore に追加し、整形なら内容を確認して再実行してください。'; $ok = $false }
            Enter-Lock
            $w = Get-Work $w.Id  # 実行中に他の記録が入っていても消さない
            $w.State.verify = [pscustomobject]@{ ok = $ok; fingerprint = $after; at = Get-Now }
            Save-Work $w "verify $(if ($ok) { 'ok' } else { 'ng' })"
            if (-not $ok) { throw '自動検証に失敗しました。' }
            Write-Out '自動検証に合格しました。'
        }
        'feature' {
            $w = Get-RequiredWork
            if (@(Get-Features $w | ForEach-Object { $_.id }) -notcontains $Arg2) { throw "features.json に $Arg2 がありません。" }
            $s = Get-FeatureState $w $Arg2
            if (-not $s) { $s = [pscustomobject]@{ built = $false; passes = $false }; Set-Prop $w.State.features $Arg2 $s }
            switch ($Arg1) {
                'built' {
                    if ($w.State.phase -ne 'build') { throw 'built は build 工程でだけ使えます。' }
                    $v = @(Test-VerifyCurrent $w (Get-Fingerprint))
                    if ($v.Count) { throw $v[0] }
                    Set-Prop $s 'built' $true; Set-Prop $s 'note' $null
                }
                'pass' {
                    if ($w.State.phase -ne 'verify') { throw 'pass は verify 工程でだけ使えます。' }
                    if (-not $Evidence) { throw '-Evidence に、実際に行った操作と観測結果を書いてください。' }
                    Set-Prop $s 'passes' $true; Set-Prop $s 'evidence' $Evidence; Set-Prop $s 'fingerprint' (Get-Fingerprint); Set-Prop $s 'note' $null
                }
                'fail' {
                    if ($w.State.phase -ne 'verify') { throw 'fail は verify 工程でだけ使えます。' }
                    if (-not $Note) { throw '-Note に、再現手順と期待との差を書いてください。' }
                    Set-Prop $s 'built' $false; Set-Prop $s 'passes' $false; Set-Prop $s 'note' $Note
                }
                default { throw 'feature built|pass|fail <id>' }
            }
            Save-Work $w "feature $Arg1 $Arg2"
            Write-Out "$Arg2 : $Arg1 を記録しました。"
        }
        { $_ -in 'approve', 'reject' } {
            # 役割名と実行者の一致は .claude/hooks/guard.ps1 が確かめる
            $w = Get-RequiredWork
            $phase = $w.State.phase
            if ($Arg1 -eq 'human') { throw 'ユーザーの承認は、本人がチャットで「承認」と入力して行います。' }
            if (@(Get-Approvers $phase) -notcontains $Arg1) { throw "$phase 工程の承認者に $Arg1 はいません (承認者: $((Get-Approvers $phase) -join ', '))。" }
            # 順番に審査する工程では、前の役の承認が済むまで記録させない
            if (@((Get-Policy).sequentialApprovals) -contains $phase) {
                $order = @(Get-Approvers $phase)
                $before = @($order[0..[array]::IndexOf($order, $Arg1)] | Where-Object { $_ -ne $Arg1 })
                $wait = @(Get-MissingApprovals $w $phase | Where-Object { $before -contains $_.Role } | ForEach-Object { $_.Role })
                if ($wait.Count) { throw "先に $($wait -join ", ") の承認が必要です。" }
            }
            if ($Command -eq 'approve') {
                if (-not $Evidence) { throw '-Evidence に、確かめたことと根拠を書いてください。' }
                $p = @(Get-GateProblems $w)
                if ($p.Count) { throw ("完了条件を満たしていないため承認できません。`n" + (($p | ForEach-Object { "- $_" }) -join "`n")) }
                Add-Approval $w $Arg1 'approve' $Evidence
            } else {
                if (-not $Note) { throw '-Note に、該当箇所、問題、直し方を書いてください。' }
                Add-Approval $w $Arg1 'reject' $Note
            }
            Write-Out (Get-StatusText $w)
        }
        'pause' {
            $w = Get-RequiredWork
            if (-not $Note) { throw '-Note に、ユーザーに決めてほしいことを書いてください。' }
            Set-Prop $w.State 'paused' $Note
            Save-Work $w "pause : $Note"
            Write-Out (Get-StatusText $w)
        }
        'resume' {
            $w = Get-RequiredWork
            Set-Prop $w.State 'paused' $null
            Save-Work $w 'resume'
            Write-Out (Get-StatusText $w)
        }
        'deploy' {
            $w = Get-RequiredWork
            if ($w.State.phase -ne 'release') { throw 'deploy は release 工程でだけ使えます。' }
            $p = @(Get-GateProblems $w)
            if ($p.Count) { throw ("出荷条件を満たしていません。`n" + (($p | ForEach-Object { "- $_" }) -join "`n")) }
            if (@(Get-MissingApprovals $w "release").Count) { throw '出荷の承認がありません。' }
            $cmd = (Get-Config).commands.deploy
            if (-not $cmd) { throw 'commands.deploy が未設定です。release.md の手順に従って出荷してください。' }
            Invoke-Step 'deploy' $cmd
            Save-Work $w "deploy $(if ($script:StepOk) { 'ok' } else { 'ng' })"
            if (-not $script:StepOk) { throw 'デプロイに失敗しました。release.md の切り戻し手順を確認してください。' }
        }
        default { throw "不明なコマンドです: $Command (help で一覧を表示)" }
    }
} catch {
    Write-Err "エラー: $($_.Exception.Message)"
    exit 1
}
