# AI 駆動開発ハーネス

要件ファイルを渡すと、Claude Code が要件確認 → 設計 → 実装 → 検証 → 出荷を進める開発環境です。ハーネスには個別の要件を書きません。言語やフレームワークは設計の工程で決まります。

## 使い方

1. このフォルダを Claude Code で開き、フックを含むプロジェクト設定を信頼する。
2. 要件を `requirements/` に置く。
3. `/dev requirements/<ファイル>` を実行する。
4. 質問に答え、3 か所で内容を読んで `承認` と入力する。直したいときは、修正点を文章で伝える。

中断したら、新しいセッションで `/dev` とだけ入力すれば続きから再開します。

| 工程 | Claude が行うこと | 成果物 | 次へ進む条件 |
|---|---|---|---|
| 要件確認 | 曖昧な点を質問し、受入基準に落とす | `requirements.md` | **承認** |
| 設計 | 設計、テスト仕様、機能の分割 | `design.md` `test-plan.md` `features.json` | **承認** |
| 実装 | 機能を一つずつ、テスト付きで作る | コード、コミット | 全機能の実装と自動検証 |
| 検証 | 別のエージェントが実際に操作して判定 | `evaluation.md` | 全機能が合格 |
| 出荷 | 出荷判定書、PR、デプロイ | `release.md` | **承認** |

成果物は `docs/work/<作業 id>/` に残ります。要望の追加や不具合の修正も、新しい要件ファイルで同じ流れを回します。出荷後の教訓は `docs/lessons.md` に残り、次の作業で読まれます。

## 必要なもの

- Claude Code、Git (`user.name` と `user.email` を設定済み)、Windows PowerShell 5.1 以降
- PR を作る場合は GitHub CLI (`gh`)
- 画面のある製品では、検証用のブラウザ操作の道具 (Playwright MCP など) を推奨

環境の点検:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File harness/harness.ps1 doctor
```

macOS / Linux では PowerShell 7 を入れ、`.claude/settings.json` と `CLAUDE.md` の `powershell` を `pwsh` に変えてください (未検証)。

## 構成

| 場所 | 役割 |
|---|---|
| `CLAUDE.md` | 毎回読まれる最小限の規則 |
| `.claude/skills/` | `dev` (入口)、工程ごとの手順、`dev-retro` (振り返り) |
| `.claude/agents/` | `spec-reviewer`、`code-reviewer`、`evaluator` |
| `.claude/hooks/` | 状態の読み込み、承認の記録、工程外の編集の拒否、終了時の点検 |
| `.claude/settings.json` | 権限とフックの登録 |
| `harness/harness.ps1` | 状態管理と完了条件の判定 |
| `harness/config.json` | 検証・起動・デプロイのコマンド (設計時に Claude が設定) |
| `harness/templates/` | 成果物のひな形。「## 」見出しが必須項目になる |

## 指示ではなく仕組みで守ること

- 設計が承認されるまで、製品コードを編集できない。
- 承認はユーザーの入力からだけ記録される。承認後に文書が変わると無効になる。
- すべての受入基準が、テストと機能に結び付いていないと設計を終えられない。
- 自動検証や合格判定の後にコードが変わると、その結果は無効になる。
- 合否を記録できるのは `evaluator` だけ。実装した側は記録できない。
- push、デプロイ、ハーネス自体の変更は、実行前に確認を求める。

フックはうっかりや近道を防ぐもので、悪意ある操作を防ぐセキュリティ境界ではありません。シェル経由の編集など、すり抜ける経路はあります。強い制限が必要なら、ブランチ保護、CI、組織の管理設定を併用してください。

## 自社に合わせる

- 文書の必須項目: `harness/templates/` に「## 」見出しを足す。
- コーディング規約やセキュリティ基準: `docs/` に置き、`CLAUDE.md` から参照する。
- CI: `harness/config.json` の `check` と `test` と同じコマンドを実行する。
- 既存プロジェクトへの導入: `.claude/`、`harness/`、`requirements/`、`docs/`、`CLAUDE.md` をコピーする。既存の `CLAUDE.md`、`.claude/settings.json`、`.gitignore` は上書きせずに統合する。

`.ps1` は BOM 付き UTF-8 で保存してください。BOM がないと Windows PowerShell 5.1 で日本語が壊れます (`doctor` で検出できます)。

## 設計の根拠

Anthropic が公開している次の指針を基にした構成です。公式の配布物ではありません。

- [Effective harnesses for long-running agents](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents): 機能一覧の JSON、進捗ファイル、一度に一機能、開始時の確認
- [Harness design for long-running application development](https://www.anthropic.com/engineering/harness-design-long-running-apps): 作る役と評価する役の分離、厳しい評価者、不要になった部品を外すこと
- [Effective context engineering for AI agents](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents): 会話の外に残すメモ、サブエージェント
- [Claude Code のベストプラクティス](https://code.claude.com/docs/en/best-practices): 短い CLAUDE.md、合否の出る検証、必須事項はフックで

記事の例では合否 `passes` を機能一覧の中に持ちますが、ここでは承認後の機能一覧を変更不可にするため `state.json` に分けています。
