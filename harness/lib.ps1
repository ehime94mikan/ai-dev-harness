# ハーネス共通ライブラリ。harness.ps1 と .claude/hooks/*.ps1 から読み込む。
# 注意: Windows PowerShell 5.1 で日本語を正しく読むため、このファイルは UTF-8 (BOM 付き) で保存すること。

$script:Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$script:Utf8 = New-Object Text.UTF8Encoding($false)
$script:Phases = @('requirements', 'design', 'build', 'verify', 'release', 'done')
$script:PhaseLabels = @{
    requirements = '要件確認'; design = '設計'; build = '実装'; verify = '検証'; release = '出荷'; done = '完了'
}
# 人の承認が必要な工程と、承認対象の成果物
$script:ApprovalFiles = @{
    requirements = @('source.md', 'requirements.md')
    design       = @('design.md', 'test-plan.md', 'features.json')
    release      = @('release.md')
}
# 成果物を編集してよい工程 (progress.md は常に編集可)
$script:FileOwner = @{
    'requirements.md' = 'requirements'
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

# 製品コード全体の指紋。検証後にコードが変わったことを検出するために使う。
function Get-Fingerprint {
    $dir = Join-Path $script:Root '.harness'
    if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory $dir) }
    $index = Join-Path $dir ('index-' + [guid]::NewGuid().ToString('N'))
    $saved = $env:GIT_INDEX_FILE
    try {
        $env:GIT_INDEX_FILE = $index
        $pathspec = @('add', '-A', '--', '.')
        foreach ($p in @((Get-Config).fingerprintExclude)) { $pathspec += ":(exclude)$p" }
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
        $body = if (Test-Path -LiteralPath $p) { (Read-Text $p) -replace "`r`n", "`n" } else { '(none)' }
        [void]$sb.Append("== $n`n$body`n")
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    -join ($sha.ComputeHash($script:Utf8.GetBytes($sb.ToString())) | ForEach-Object { $_.ToString('x2') })
}
# none / stale / valid
function Get-ApprovalStatus($Work, [string]$Phase) {
    $a = $Work.State.approvals.$Phase
    if (-not $a) { return 'none' }
    if ($a.hash -ne (Get-PhaseHash $Work $Phase)) { return 'stale' }
    'valid'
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

# 現在工程の完了条件を検査し、問題点を文字列で返す。何も返さなければ合格。
function Get-GateProblems($Work) {
    $phase = $Work.State.phase
    $idx = [array]::IndexOf($script:Phases, $phase)
    foreach ($p in $script:Phases[0..$idx]) {
        if ($p -eq $phase -or -not $script:ApprovalFiles.ContainsKey($p)) { continue }
        $s = Get-ApprovalStatus $Work $p
        if ($s -ne 'valid') { "$($script:PhaseLabels[$p])の承認が無効です ($s)。harness.ps1 reopen $p で戻り、再承認を受けてください" }
    }
    switch ($phase) {
        'requirements' {
            Test-Doc $Work 'requirements.md'
            $r = Get-Requirements $Work
            if (-not $r.Req.Count) { 'requirements.md: 「### REQ-001: 」形式の要件がありません' }
            foreach ($q in $r.Req) {
                $prefix = $q -replace '^REQ', 'AC'
                if (-not @($r.Ac | Where-Object { $_ -like "$prefix-*" }).Count) { "${q}: 受入基準 ($prefix-1 など) がありません" }
            }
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

# 承認の記録。人の発言を受け取る on-prompt フックからだけ呼ぶ。
function Add-Approval($Work) {
    $phase = $Work.State.phase
    $by = "$(Invoke-Git @('config', 'user.name'))"
    if (-not $by) { $by = [Environment]::UserName }
    Set-Prop $Work.State.approvals $phase ([pscustomobject]@{ hash = (Get-PhaseHash $Work $phase); at = Get-Now; by = $by })
    Save-Work $Work "approve $phase"
}

function Get-StatusText($Work) {
    $s = $Work.State
    $lines = @("作業: $($Work.Id)  「$($s.title)」", "場所: docs/work/$($Work.Id)/", "工程: $($s.phase) ($($script:PhaseLabels[$s.phase]))")
    if ($s.phase -eq 'done') { return ($lines -join "`n") }
    $ap = foreach ($p in $script:Phases) {
        if ($script:ApprovalFiles.ContainsKey($p)) { "$($script:PhaseLabels[$p])=$(Get-ApprovalStatus $Work $p)" }
    }
    $lines += '承認: ' + ($ap -join ', ')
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
    if ($problems.Count) {
        $lines += 'この工程の残り:'
        $lines += @($problems | ForEach-Object { "  - $_" })
    } elseif ($script:ApprovalFiles.ContainsKey($s.phase) -and (Get-ApprovalStatus $Work $s.phase) -ne 'valid') {
        $lines += '完了条件を満たしています。ユーザーの「承認」待ちです。'
    } else {
        $lines += '完了条件を満たしています。harness.ps1 advance で次へ進めます。'
    }
    $lines -join "`n"
}
