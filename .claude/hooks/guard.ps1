# PreToolUse: 工程に合わない編集と、判定・状態の書き換えを止める。終了コード 2 で拒否。
# うっかりや近道を防ぐ仕組みであり、悪意ある操作を防ぐ境界ではない。
$ErrorActionPreference = 'Stop'
function Deny([string]$Reason) { Write-Err "[ハーネス] $Reason"; exit 2 }
try {
    . (Join-Path $PSScriptRoot '../../harness/lib.ps1')
    $in = Read-HookInput

    if ($in.tool_name -in 'Bash', 'PowerShell') {
        $cmd = "$($in.tool_input.command)"
        # push: 出荷承認済みの作業ブランチだけ自動で許し、それ以外は人に確認する
        if ($cmd -match '\bgit\b[^;&|\r\n]*\spush\b') {
            $w = Get-ActiveWork
            $own = $cmd -match '^\s*git\s+push\s+(?:-u\s+|--set-upstream\s+)?origin\s+work/[\w.-]+\s*$'
            $ready = $w -and ($w.State.phase -eq 'done' -or ($w.State.phase -eq 'release' -and -not @(Get-MissingApprovals $w 'release').Count))
            if (-not ($own -and $ready)) {
                Write-Out (@{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = 'ask'; permissionDecisionReason = '[ハーネス] 出荷承認済みの作業ブランチ以外への push です。' } } | ConvertTo-Json -Compress -Depth 4)
                exit 0
            }
        }
        $plainGit = $cmd -match '^\s*git\s' -and $cmd -notmatch '[;&|>`]|\$\('
        if ($plainGit) { exit 0 }
        if ($cmd -match 'harness\.ps1' -and $cmd -match 'feature[\s"'']+(pass|fail)\b' -and $in.agent_type -ne 'evaluator') {
            Deny '合否を記録できるのは evaluator サブエージェントだけです。/dev-verify の手順で evaluator に依頼してください。'
        }
        if ($cmd -match 'harness\.ps1["'']?\s+(?:-Command\s+)?["'']?(?:approve|reject)\b') {
            $role = if ($cmd -match 'harness\.ps1["'']?\s+(?:-Command\s+)?["'']?(?:approve|reject)["'']?\s+(?:-Arg1\s+)?["'']?([\w-]+)') { $Matches[1] }
            if (-not $role -or $in.agent_type -ne $role) { Deny "この承認を記録できるのは $role サブエージェント本人だけです。成果物を示して $role に審査を依頼してください。" }
        }
        if ($cmd -match 'on-prompt') { Deny '承認はユーザー本人がチャットで「承認」と入力して行います。' }
        if ($cmd -match 'state\.json') { Deny 'state.json は直接扱わず、harness.ps1 を使ってください (参照は status)。' }
        exit 0
    }

    $path = if ($in.tool_input.file_path) { $in.tool_input.file_path } else { $in.tool_input.notebook_path }
    if (-not $path) { exit 0 }
    if ($path -match '^/([a-zA-Z])/(.*)$' -and $env:OS -eq 'Windows_NT') { $path = "$($Matches[1]):/$($Matches[2])" }  # Git Bash 形式
    if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $(if ($in.cwd) { $in.cwd } else { $script:Root }) $path }
    $full = [IO.Path]::GetFullPath($path)
    $base = $script:Root.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    if (-not $full.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { exit 0 }
    $rel = $full.Substring($base.Length) -replace '\\', '/'

    # 審査する側が対象を直すと自己承認になるため、判定役には成果物とコードを編集させない
    $judges = @('evaluator', 'spec-reviewer') + @((Get-Policy).approvals.PSObject.Properties | ForEach-Object { $_.Value })
    if ($in.agent_type -and $judges -contains $in.agent_type -and -not ($in.agent_type -eq 'evaluator' -and $rel -match '^docs/work/[^/]+/evaluation\.md$')) {
        Deny "$($in.agent_type) は審査役なので編集できません。指摘を記録し、修正は担当エージェントに任せてください。"
    }

    if ($rel -match '^docs/work/([^/]+)/([^/]+)$') {
        $id = $Matches[1]; $name = $Matches[2]
        if ($name -eq 'state.json') { Deny 'state.json は harness.ps1 だけが更新します。' }
        if ($name -eq 'source.md') { Deny 'source.md は受領した要件の原本です。解釈や変更は requirements.md に書いてください。' }
        $owner = $script:FileOwner[$name]
        $w = Get-Work $id
        if ($owner -and $w -and $w.State.phase -ne $owner) {
            Deny "$name を編集できるのは $owner 工程だけです (現在 $($w.State.phase))。変更が必要なら、ユーザーに理由を伝えて harness.ps1 reopen $owner -Note <理由> で戻ってください。"
        }
        exit 0
    }
    if ($rel -match '^(docs|requirements|harness|\.claude)/' -or $rel -in 'README.md', 'CLAUDE.md', 'CLAUDE.local.md', 'CHANGELOG.md', '.gitignore', '.gitattributes') { exit 0 }

    $w = Get-ActiveWork
    if (-not $w) { Deny '製品コードの変更には作業の開始が必要です。/dev <要件ファイル> で開始してください。' }
    if ($w.State.phase -ne 'build') {
        Deny "製品コードを変更できるのは build 工程だけです (現在 $($w.State.phase))。設計承認前なら先に設計を終え、検証以降なら harness.ps1 reopen build -Note <理由> で戻ってください。"
    }
    exit 0
} catch {
    [Console]::Error.WriteLine("[harness] guard failed: $($_.Exception.Message)")
    exit 2
}
