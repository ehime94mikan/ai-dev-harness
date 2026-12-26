# AI 駆動開発ハーネス

要件ファイルを渡すと、Claude Code が要件確認 → 設計 → 実装 → 検証 → 出荷を進める開発環境です。ハーネスには個別の要件を書きません。言語やフレームワークは設計の工程で決まります。

## 使い方

1. このフォルダを Claude Code で開き、フックを含むプロジェクト設定を信頼する。
2. 要件を `requirements/` に置く。
3. `/dev requirements/<ファイル>` を実行する。
4. 質問に答え、要件定義書を読んで `承認` と入力する。直したいときは、修正点を文章で伝える。
5. あとは PR ができるまで待つ。最後に PR を確認してマージする。

中断したら、新しいセッションで `/dev` とだけ入力すれば続きから再開します。

| 工程 | 作る役 | 承認する役 | 成果物 |
|---|---|---|---|
| 要件確認 | requirements-analyst、functional-analyst、nonfunctional-analyst、architecture-analyst | requirements-verifier、requirements-evaluator の後に **あなた** | `analysis.md` `requirements.md` |
| 設計 | designer、test-designer | design-approver、test-approver | `design.md` `features.json` `test-plan.md` |
| 実装 | implementer (機能ごとに起動) | code-approver、test-approver | コード、テスト、コミット |
| 検証 | - | evaluator (実際に操作して判定) | `evaluation.md` |
| 出荷 | 進行役 | release-approver | `release.md`、PR |

### 要件確認の進み方

```mermaid
flowchart LR
  S[要件ファイル] --> A[分析担当]
  A --> F[機能要件]
  A --> N[非機能要件]
  A --> R[実現性と制約]
  F --> I[分析担当が統合]
  N --> I
  R --> I
  I --> Q{質問があるか}
  Q -- あり --> U1[あなたが回答] --> V
  Q -- なし --> V[検閲 1: 原本との照合]
  V --> E[検閲 2: 総合評価]
  E --> U2[あなたが承認]
  V -. 差戻し .-> I
  E -. 差戻し .-> I
```

小さな変更では、機能、非機能、実現性の専門担当を省きます。分担の理由と参考にした資料は `harness/requirements-basis.md` にあります。

### あなたの番が来るとき

止まるたびに「あなたの番です」と、何をすればよいかが表示されます。表示がなければ操作は不要です。

- 要件の質問と承認
- 要件にない判断や、認証情報などが必要になったとき
- 同じ工程で差戻しが 3 回に達したとき
- デプロイの実行前 (`commands.deploy` を設定した場合)
- PR の確認とマージ

ツールの実行許可を求める画面を減らすには、信頼できる環境で Claude Code を自動モードにします。プロジェクトの設定からは自動モードにできないため、起動後に切り替えてください。

### 承認者を変える

`harness/policy.json` の `approvals` で決めます。たとえば設計も自分で見たいときは、`"design": ["design-approver", "test-approver", "human"]` とします。`human` がユーザーです。`maxRejects` は差戻しの上限、`autoContinue` は途中で止まったときの自動続行です。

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
| `.claude/agents/` | 要件の担当 4 つと検閲役 2 つ、設計以降の作る役 3 つと承認・判定する役 5 つ |
| `.claude/hooks/` | 状態の読み込み、承認の記録、工程外の編集の拒否、次の担当の表示と自動続行 |
| `.claude/settings.json` | 権限とフックの登録 |
| `harness/harness.ps1` | 状態管理と完了条件の判定 |
| `harness/policy.json` | 承認者の割当て、差戻しの上限、自動続行 |
| `harness/config.json` | 検証・起動・デプロイのコマンド (設計時に Claude が設定) |
| `harness/templates/` | 成果物のひな形。「## 」見出しが必須項目になる |

## 指示ではなく仕組みで守ること

- 設計が承認されるまで、製品コードを編集できない。
- 要件の承認は、ユーザーの入力からだけ記録される。 2 人の検閲役が承認するまでは、「承認」と入力しても記録されない。
- 原本の要求は、原文の引用で要件とつながる。引用が原本と違う、要件に反映されていない、出典のない要件がある場合は、審査に進めない。
- AI の承認は、その役のエージェント本人しか記録できない。審査役は、成果物やコードを編集できない。
- 承認後に対象の文書やコードが変わると、承認は無効になる。
- すべての受入基準が、テストと機能に結び付いていないと設計を終えられない。
- 自動検証や合格判定の後にコードが変わると、その結果は無効になる。
- 合否を記録できるのは `evaluator` だけ。実装した側は記録できない。
- 自動で push できるのは、出荷承認済みの `work/` ブランチだけ。デプロイ、マージ、ハーネス自体の変更は、実行前に確認を求める。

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
