# ハーネス共通ライブラリ。harness.ps1 と .claude/hooks/*.ps1 から読み込む。
# 注意: Windows PowerShell 5.1 で日本語を正しく読むため、このファイルは UTF-8 (BOM 付き) で保存すること。

$script:Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$script:Utf8 = New-Object Text.UTF8Encoding($false)
$script:Phases = @('requirements', 'design', 'build', 'verify', 'release', 'done')
$script:PhaseLabels = @{
    requirements = '要件確認'; design = '設計'; build = '実装'; verify = '検証'; release = '出荷'; done = '完了'
}
# 承認の対象になる成果物。ここにない工程 (build) は製品コード全体が対象
$script:ApprovalFiles = @{
    requirements = @("source.md", "analysis.md", "requirements.md")
    design       = @('design.md', 'test-plan.md', 'features.json')
    release      = @('release.md')
}
# 成果物を編集してよい工程 (progress.md は常に編集可)
$script:FileOwner = @{
    'requirements.md' = 'requirements'
    "analysis.md" = "requirements"; "req-functional.md" = "requirements"; "req-nonfunctional.md" = "requirements"; "req-architecture.md" = "requirements"
    'design.md' = 'design'; 'test-plan.md' = 'design'; 'features.json' = 'design'
    'evaluation.md' = 'verify'; 'release.md' = 'release'
}

# ---------- 入出力 ----------
function Write-Out([string]$Text) {
    $b = $script:Utf8.GetBytes($Text + "`n")
    $s = [Console]::OpenStandardOutput(); $s.Write($b, 0, $b.Length); $s.Flush()
}
function Write-Err([string]$Text) {
    $b = $script:Utf8.GetBytes($Text + "`n")
    $s = [Console]::OpenStandardError(); $s.Write($b, 0, $b.Length); $s.Flush()
}
function Read-HookInput {
    $r = New-Object IO.StreamReader([Console]::OpenStandardInput(), $script:Utf8)
    $r.ReadToEnd() | ConvertFrom-Json
}
function Read-Text([string]$Path) { [IO.File]::ReadAllText($Path, $script:Utf8) }
function Write-Text([string]$Path, [string]$Text) { [IO.File]::WriteAllText($Path, $Text, $script:Utf8) }
function Get-Now { (Get-Date).ToString('yyyy-MM-dd HH:mm') }
function Set-Prop($Object, [string]$Name, $Value) {
    $Object | Add-Member -MemberType NoteProperty -Name $Name -Value $Value -Force
}

# ---------- Git / 設定 ----------
function Invoke-Git([string[]]$GitArgs) {
    # 5.1 では stderr 出力が例外扱いになるため、この関数内だけ Continue にする
    $ErrorActionPreference = 'Continue'
    & git -C $script:Root -c core.quotepath=off @GitArgs 2>$null
}
function Get-Config { Read-Text (Join-Path $script:Root 'harness/config.json') | ConvertFrom-Json }
function Get-Policy { Read-Text (Join-Path $script:Root "harness/policy.json") | ConvertFrom-Json }

# 製品コード全体の指紋。検証後にコードが変わったことを検出するために使う。
function Get-Fingerprint {
    $dir = Join-Path $script:Root '.harness'
    if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory $dir) }
    $index = Join-Path $dir ('index-' + [guid]::NewGuid().ToString('N'))
    $saved = $env:GIT_INDEX_FILE
    try {
        $env:GIT_INDEX_FILE = $index
        $pathspec = @('add', '-A', '--', '.')
        foreach ($p in @((Get-Policy).fingerprintExclude)) { $pathspec += ":(exclude)$p" }
        [void](Invoke-Git $pathspec)
        if ($LASTEXITCODE -ne 0) { throw 'コードの指紋を計算できません (git add が失敗)。' }
        $tree = Invoke-Git @('write-tree')
        if (-not $tree) { throw 'コードの指紋を計算できません (git write-tree が失敗)。' }
        "$tree".Trim()
    } finally {
        $env:GIT_INDEX_FILE = $saved
        Remove-Item $index, "$index.lock" -Force -ErrorAction SilentlyContinue
    }
}

# 審査役が並行して記録しても上書きし合わないようにする。解放はプロセスの終了に任せる。
function Enter-Lock {
    $dir = Join-Path $script:Root '.harness'
    if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory $dir) }
    $until = (Get-Date).AddSeconds(30)
    while ($true) {
        try { $script:Lock = [IO.File]::Open((Join-Path $dir 'lock'), 'OpenOrCreate', 'ReadWrite', 'None'); return }
        catch [IO.IOException] { if ((Get-Date) -gt $until) { throw '他のハーネスのコマンドが終わりません。少し待って再実行してください。' }; Start-Sleep -Milliseconds 100 }
    }
}

# ---------- 作業 (work) ----------
function Get-WorkRoot { Join-Path $script:Root 'docs/work' }
function Get-Work([string]$Id) {
    $dir = Join-Path (Get-WorkRoot) $Id
    $path = Join-Path $dir 'state.json'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    [pscustomobject]@{ Id = $Id; Dir = $dir; State = (Read-Text $path | ConvertFrom-Json) }
}
function Get-AllWorks {
    if (Test-Path (Get-WorkRoot)) {
        Get-ChildItem (Get-WorkRoot) -Directory | Sort-Object Name | ForEach-Object { Get-Work $_.Name } | Where-Object { $_ }
    }
}
function Get-ActiveWork {
    $f = Join-Path $script:Root '.harness/active'
    if (Test-Path $f) {
        $w = Get-Work ((Read-Text $f).Trim())
        if ($w) { return $w }
    }
    # 未選択でも、進行中が 1 件だけなら自動で選ぶ
    $open = @(Get-AllWorks | Where-Object { $_.State.phase -ne 'done' })
    if ($open.Count -eq 1) { return $open[0] }
    $null
}
function Set-ActiveWork([string]$Id) {
    $dir = Join-Path $script:Root '.harness'
    if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory $dir) }
    Write-Text (Join-Path $dir 'active') $Id
}
function Save-Work($Work, [string]$Event) {
    if ($Event) { $Work.State.history = @($Work.State.history) + @([pscustomobject]@{ at = Get-Now; event = $Event }) }
    Write-Text (Join-Path $Work.Dir 'state.json') ((($Work.State | ConvertTo-Json -Depth 10) -replace "`r`n", "`n") + "`n")
}

# ---------- 成果物の検査 ----------
function Get-DocText($Work, [string]$Name) {
    $p = Join-Path $Work.Dir $Name
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    [regex]::Replace((Read-Text $p), '(?s)<!--.*?-->', '')
}
function Get-Matches([string]$Text, [string]$Pattern) {
    @([regex]::Matches($Text, $Pattern, 'Multiline') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
}
# 必須見出しはテンプレートの「## 」から導く。テンプレートを変えれば検査も変わる。
function Test-Doc($Work, [string]$Name) {
    $text = Get-DocText $Work $Name
    if ($null -eq $text) { return "$Name がありません" }
    $template = Read-Text (Join-Path $script:Root "harness/templates/$Name")
    foreach ($h in (Get-Matches $template '^##[ \t]+(.+?)[ \t]*\r?$')) {
        if ($text -notmatch ('(?m)^##[ \t]+' + [regex]::Escape($h) + '[ \t]*\r?$')) { "${Name}: 見出し「$h」がありません" }
    }
    $n = [regex]::Matches($text, '【記入】').Count
    if ($n) { "${Name}: 未記入の箇所【記入】が $n 件あります" }
    $q = [regex]::Matches($text, '\[未解決\]').Count
    if ($q) { "${Name}: [未解決] の項目が $q 件あります" }
}
function Get-Requirements($Work) {
    $t = "$(Get-DocText $Work 'requirements.md')"
    [pscustomobject]@{
        Req = @(Get-Matches $t '^###[ \t]+(REQ-\d{3})\b')
        Ac  = @(Get-Matches $t '^[ \t]*-[ \t]+(AC-\d{3}-\d+)\b')
    }
}
function Get-Features($Work) {
    $p = Join-Path $Work.Dir 'features.json'
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    @((Read-Text $p | ConvertFrom-Json).features | Where-Object { $_ })
}
function Get-FeatureState($Work, [string]$Id) { $Work.State.features.$Id }

function Get-PhaseHash($Work, [string]$Phase) {
    $sb = New-Object Text.StringBuilder
    foreach ($n in $script:ApprovalFiles[$Phase]) {
        $p = Join-Path $Work.Dir $n
        if ($n -eq "analysis.md" -and -not (Test-Path -LiteralPath $p)) { continue }  # 導入前に始めた作業の承認を無効にしない
        $body = if (Test-Path -LiteralPath $p) { (Read-Text $p) -replace "`r`n", "`n" } else { '(none)' }
        [void]$sb.Append("== $n`n$body`n")
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    -join ($sha.ComputeHash($script:Utf8.GetBytes($sb.ToString())) | ForEach-Object { $_.ToString('x2') })
}
function Test-VerifyCurrent($Work, [string]$Fingerprint) {
    $v = $Work.State.verify
    if (-not $v) { '自動検証が未実行です (harness.ps1 verify)' }
    elseif (-not $v.ok) { '直近の自動検証が失敗しています' }
    elseif ($v.fingerprint -ne $Fingerprint) { '自動検証の後にコードが変わっています。harness.ps1 verify を再実行してください' }
}
function Test-FeaturesPassed($Work, [string]$Fingerprint) {
    foreach ($f in (Get-Features $Work)) {
        $s = Get-FeatureState $Work $f.id
        if (-not $s.passes) { "$($f.id): evaluator の合格判定がありません" }
        elseif ($s.fingerprint -ne $Fingerprint) { "$($f.id): 合格判定の後にコードが変わっています" }
    }
}

# 要件の検査: 原本 (source.md) の要求が、引用のまま漏れなく要件につながっているか
function Test-Requirements($Work) {
    Test-Doc $Work 'analysis.md'
    Test-Doc $Work 'requirements.md'
    $analysis = "$(Get-DocText $Work 'analysis.md')"
    $text = "$(Get-DocText $Work 'requirements.md')"
    $r = Get-Requirements $Work

    # 規模が標準なら、3 人の専門担当の調査が必要
    if ($analysis -notmatch '(?m)^-[ \t]*規模[ \t]*[:：][ \t]*(小|標準)') { 'analysis.md: 「- 規模: 標準」または「- 規模: 小」を書いてください' }
    elseif ($Matches[1] -eq '標準') { foreach ($n in 'req-functional.md', 'req-nonfunctional.md', 'req-architecture.md') { Test-Doc $Work $n } }

    $squash = { param($s) $s -replace '[\s\u3000]+', '' }
    $source = & $squash (Read-Text (Join-Path $Work.Dir 'source.md'))
    $src = @([regex]::Matches($analysis, '(?m)^[ \t]*-[ \t]+(SRC-\d{3})[ \t]*[:：][ \t]*「(.+?)」[ \t]*(?:[(（].*)?\r?$'))
    if (-not $src.Count) { 'analysis.md: 「- SRC-001: 「原文の引用」」形式の原本の要求がありません' }
    foreach ($m in $src) {
        $id = $m.Groups[1].Value
        if (-not $source.Contains((& $squash $m.Groups[2].Value))) { "analysis.md: $id の引用が source.md にありません。原文のまま引用してください" }
        if ($text -notmatch "$id\b") { "requirements.md: $id が反映されていません (要件の出典か、対象外の欄に書いてください)" }
    }
    $known = @($src | ForEach-Object { $_.Groups[1].Value }) + @(Get-Matches $text '^[ \t]*-[ \t]+(Q-\d{3})\b')

    if (-not $r.Req.Count) { 'requirements.md: 「### REQ-001: 」形式の要件がありません' }
    foreach ($q in $r.Req) {
        $prefix = $q -replace '^REQ', 'AC'
        if (-not @($r.Ac | Where-Object { $_ -like "$prefix-*" }).Count) { "${q}: 受入基準 ($prefix-1 など) がありません" }
        $block = [regex]::Match($text, "(?ms)^###[ \t]+$q\b.*?(?=^##|\z)").Value
        $line = [regex]::Match($block, '出典[ \t]*[:：][^\r\n]*').Value
        $refs = @([regex]::Matches($line, '\b(?:SRC|Q)-\d{3}\b') | ForEach-Object { $_.Value })
        if (-not $refs.Count) { "${q}: 出典 (SRC-001 か Q-001) がありません。原本にも回答にもない要求は、対象外の欄に提案として書いてください" }
        foreach ($x in $refs) { if ($known -notcontains $x) { "${q}: 出典 $x が存在しません" } }
    }
    foreach ($c in @((Get-Policy).nonFunctionalCategories | Where-Object { $_ })) {
        if ($text -notmatch ('(?m)^\|[ \t]*' + [regex]::Escape($c) + '[ \t]*\|')) { "requirements.md: 非機能要件の表に「$c」の行がありません (該当なしなら理由を書く)" }
    }
}

# 現在工程の完了条件を検査し、問題点を文字列で返す。何も返さなければ合格。
function Get-GateProblems($Work) {
    $phase = $Work.State.phase
    $idx = [array]::IndexOf($script:Phases, $phase)
    foreach ($p in $script:Phases[0..$idx]) {
        if ($p -eq $phase) { continue }
        $m = @(Get-MissingApprovals $Work $p)
        if ($m.Count) { "$($script:PhaseLabels[$p])の承認が無効です ($(($m | ForEach-Object { $_.Role }) -join ", "))。harness.ps1 reopen $p で戻り、審査を受け直してください" }
    }
    switch ($phase) {
        'requirements' {
            Test-Requirements $Work
        }
        'design' {
            Test-Doc $Work 'design.md'
            Test-Doc $Work 'test-plan.md'
            $r = Get-Requirements $Work
            $design = "$(Get-DocText $Work 'design.md')"
            $plan = "$(Get-DocText $Work 'test-plan.md')"
            foreach ($q in $r.Req) { if ($design -notmatch "$q\b") { "design.md: $q への言及がありません" } }
            foreach ($a in $r.Ac) { if ($plan -notmatch "$a\b") { "test-plan.md: $a のテストがありません" } }
            try { $fs = @(Get-Features $Work) } catch { "features.json: JSON として読めません"; return }
            if (-not $fs.Count) { 'features.json: 機能がありません' }
            $covered = @($fs | ForEach-Object { $_.acceptance })
            foreach ($a in $r.Ac) { if ($covered -notcontains $a) { "features.json: $a を満たす機能がありません" } }
            foreach ($a in ($covered | Where-Object { $_ } | Sort-Object -Unique)) {
                if ($r.Ac -notcontains $a) { "features.json: $a は要件に存在しません" }
            }
            foreach ($f in $fs) {
                if ("$($f.id)" -notmatch '^F-\d{3}$') { "features.json: id「$($f.id)」は F-001 形式にしてください" }
                if (-not @($f.acceptance | Where-Object { $_ }).Count) { "features.json: $($f.id) に acceptance がありません" }
                if (-not @($f.steps | Where-Object { $_ }).Count) { "features.json: $($f.id) に確認手順 steps がありません" }
            }
            foreach ($g in ($fs | Group-Object id | Where-Object { $_.Count -gt 1 })) { "features.json: id $($g.Name) が重複しています" }
        }
        'build' {
            foreach ($f in (Get-Features $Work)) {
                if (-not (Get-FeatureState $Work $f.id).built) { "$($f.id): 未実装です" }
            }
            Test-VerifyCurrent $Work (Get-Fingerprint)
            if (@(Invoke-Git @('status', '--porcelain', '--', '.', ':(exclude)docs')).Count) { 'コミットしていない変更があります' }
        }
        'verify' {
            Test-Doc $Work 'evaluation.md'
            $fp = Get-Fingerprint
            Test-VerifyCurrent $Work $fp
            Test-FeaturesPassed $Work $fp
        }
        'release' {
            Test-Doc $Work 'release.md'
            $fp = Get-Fingerprint
            Test-VerifyCurrent $Work $fp
            Test-FeaturesPassed $Work $fp
        }
    }
}

# ---------- 承認 ----------
# 誰の承認が必要かは policy.json で決める。human はユーザー本人、それ以外はサブエージェント名。
function Get-Approvers([string]$Phase) { @((Get-Policy).approvals.$Phase | Where-Object { $_ }) }
function Get-ApprovalHash($Work, [string]$Phase) {
    if ($script:ApprovalFiles.ContainsKey($Phase)) { Get-PhaseHash $Work $Phase } else { Get-Fingerprint }
}
function Get-ApprovalRecord($Work, [string]$Phase, [string]$Role) {
    $a = $Work.State.approvals.$Phase
    if ($a.hash) { return $a }  # 旧形式 (工程ごとに 1 件) の承認も有効とする
    $a.$Role
}
# none (未) / stale (対象が変わった) / rejected (差戻し) / valid (済)
function Get-ApprovalStatus($Work, [string]$Phase, [string]$Role, [string]$Hash) {
    $r = Get-ApprovalRecord $Work $Phase $Role
    if (-not $r) { return 'none' }
    if ($r.hash -ne $Hash) { return 'stale' }
    if ($r.verdict -eq 'reject') { return 'rejected' }
    'valid'
}
function Get-MissingApprovals($Work, [string]$Phase) {
    $roles = @(Get-Approvers $Phase)
    if (-not $roles.Count) { return }
    # 終わった工程は、そのとき承認した役だけを確かめる (途中で policy.json を変えても無効にしない)
    $a = $Work.State.approvals.$Phase
    if ($a -and [array]::IndexOf($script:Phases, $Phase) -lt [array]::IndexOf($script:Phases, $Work.State.phase)) {
        $roles = if ($a.hash) { @("human") } else { @($a.PSObject.Properties | ForEach-Object { $_.Name }) }
    }
    $hash = Get-ApprovalHash $Work $Phase
    foreach ($r in $roles) {
        $s = Get-ApprovalStatus $Work $Phase $r $hash
        if ($s -ne 'valid') { [pscustomobject]@{ Role = $r; Status = $s } }
    }
}
function Add-Approval($Work, [string]$Role, [string]$Verdict, [string]$Text) {
    $phase = $Work.State.phase
    $a = $Work.State.approvals.$phase
    if (-not $a -or $a.hash) { $a = [pscustomobject]@{}; Set-Prop $Work.State.approvals $phase $a }
    $by = $Role
    if ($Role -eq 'human') { $by = "$(Invoke-Git @('config', 'user.name'))"; if (-not $by) { $by = [Environment]::UserName } }
    Set-Prop $a $Role ([pscustomobject]@{ verdict = $Verdict; hash = (Get-ApprovalHash $Work $phase); at = Get-Now; by = $by; note = $Text })
    if ($Verdict -eq 'reject') {
        if (-not $Work.State.rejects) { Set-Prop $Work.State 'rejects' ([pscustomobject]@{}) }
        Set-Prop $Work.State.rejects $phase (1 + [int]$Work.State.rejects.$phase)
    }
    Save-Work $Work "$Verdict $phase by $Role"
}

# 次に動くのは誰か。Who は you (ユーザー) / ai / none。
function Get-NextAction($Work) {
    $s = $Work.State; $phase = $s.phase
    $new = { param($who, $text) [pscustomobject]@{ Who = $who; Text = $text } }
    if ($phase -eq 'done') { return & $new 'none' '完了しています。' }
    if ($s.paused) { return & $new 'you' "判断が必要です: $($s.paused)" }
    $max = [int](Get-Policy).maxRejects
    if ($max -and [int]$s.rejects.$phase -ge $max) {
        return & $new 'you' "$($script:PhaseLabels[$phase])が $max 回差し戻されました。進め方を指示してください。"
    }
    if (@(Get-GateProblems $Work).Count) {
        $worker = @{
            requirements = "dev-requirements の手順で、requirements-analyst と専門担当に残りの項目を依頼する。ユーザーへの質問は AskUserQuestion で行う"
            design = 'designer と test-designer に、残りの項目を依頼する'
            build = '未実装の機能があれば implementer に 1 件依頼する。なければ harness.ps1 verify を実行する'
            verify = 'evaluator に検証を依頼する。不合格があれば reopen build で戻る'
            release = 'dev-release の手順で release.md をまとめる'
        }[$phase]
        return & $new 'ai' $worker
    }
    $missing = @(Get-MissingApprovals $Work $phase)
    $ai = @($missing | Where-Object { $_.Role -ne 'human' })
    $rejected = @($ai | Where-Object { $_.Status -eq 'rejected' })
    if ($rejected.Count) { return & $new 'ai' ("差戻しの指摘を担当エージェントに直させる: " + (($rejected | ForEach-Object { $_.Role }) -join ', ')) }
    if ($ai.Count -gt 1 -and @((Get-Policy).sequentialApprovals) -contains $phase) { $ai = @($ai[0]) }
    if ($ai.Count) { return & $new 'ai' ("承認の審査を依頼する: " + (($ai | ForEach-Object { $_.Role }) -join ', ')) }
    if ($missing.Count) {
        $files = ($script:ApprovalFiles[$phase] | Where-Object { $_ -notin "source.md", "analysis.md" } | ForEach-Object { "docs/work/$($Work.Id)/$_" }) -join ', '
        return & $new 'you' "$($script:PhaseLabels[$phase])の承認待ちです。$files を確認し、よければ「承認」と入力、直すなら修正点を入力してください。"
    }
    if ($phase -eq 'release') { return & $new 'ai' 'dev-release の「承認後」の手順で出荷し、確認後に harness.ps1 advance を実行する' }
    & $new 'ai' 'harness.ps1 advance で次の工程へ進む'
}

function Get-StatusText($Work) {
    $s = $Work.State
    $lines = @("作業: $($Work.Id)  「$($s.title)」", "場所: docs/work/$($Work.Id)/", "工程: $($s.phase) ($($script:PhaseLabels[$s.phase]))")
    if ($s.phase -eq 'done') { return ($lines -join "`n") }
    $words = @{ none = '未'; stale = '要再審査'; rejected = '差戻し'; valid = '済' }
    $now = [array]::IndexOf($script:Phases, $s.phase)
    $lines += '承認:'
    foreach ($p in $script:Phases) {
        $roles = @(Get-Approvers $p)
        if (-not $roles.Count) { continue }
        $hash = if ([array]::IndexOf($script:Phases, $p) -le $now) { Get-ApprovalHash $Work $p } else { '' }
        $parts = foreach ($r in $roles) {
            $name = if ($r -eq 'human') { 'あなた' } else { $r }
            $st = if ($hash) { Get-ApprovalStatus $Work $p $r $hash } else { 'none' }
            "$name=$($words[$st])"
            if ($st -eq 'rejected') { $notes += @("  差戻し ($r): $((Get-ApprovalRecord $Work $p $r).note)") }
        }
        $lines += "  $($script:PhaseLabels[$p]): $($parts -join ', ')"
    }
    if ($s.reopenReason) { $lines += "戻った理由: $($s.reopenReason) (まだなら担当エージェントに直させてから審査へ)" }
    if ($notes) { $lines += $notes }
    try { $fs = @(Get-Features $Work) } catch { $fs = @() }
    if ($fs.Count -and $s.phase -ne 'requirements') {
        $lines += '機能:'
        foreach ($f in $fs) {
            $st = Get-FeatureState $Work $f.id
            $mark = if ($st.passes) { '合格' } elseif ($st.built) { '実装済' } else { '未実装' }
            $line = "  [$mark] $($f.id) $($f.title)"
            if ($st.note) { $line += "  差戻し理由: $($st.note)" }
            $lines += $line
        }
    }
    $problems = @(Get-GateProblems $Work)
    if ($problems.Count) { $lines += 'この工程の残り:'; $lines += @($problems | ForEach-Object { "  - $_" }) }
    $n = Get-NextAction $Work
    if ($n.Who -eq "you" -and -not $s.paused) {
        foreach ($r in @(Get-Approvers $s.phase | Where-Object { $_ -ne "human" })) {
            $rec = Get-ApprovalRecord $Work $s.phase $r
            if ($rec.verdict -eq "approve" -and $rec.note) { $lines += "審査の所見 ($r): $($rec.note)" }
        }
    }
    $who = if ($n.Who -eq 'you') { 'あなた' } else { 'AI' }
    $lines += "▶ 次の担当: $who - $($n.Text)"
    $lines -join "`n"
}
