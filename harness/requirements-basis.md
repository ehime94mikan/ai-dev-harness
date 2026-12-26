# 要件工程の設計根拠

2026-12-26 に公開資料を調べ、要件工程の分担に反映した記録です。モデルや資料が新しくなったら見直してください。

## 採用した考え方

| 指針 | 出典 | このハーネスでの反映 |
|---|---|---|
| まず単純に作り、必要なときだけ複雑にする | [Anthropic: Building effective agents](https://www.anthropic.com/engineering/building-effective-agents)、[OpenAI: A practical guide to building agents](https://cdn.openai.com/business-guides-and-resources/a-practical-guide-to-building-agents.pdf) | 規模が「小」なら専門担当を起動しない |
| 独立して進められる仕事は並行させ、文脈の共有や依存が多い仕事は分けない | [Anthropic: Multi-agent research system](https://www.anthropic.com/engineering/multi-agent-research-system) | 機能、非機能、実現性の検討だけを並行させ、要件定義書の書き手は 1 人にする |
| 依頼には、目的、出力形式、使う資料、担当範囲を含める | 同上 | 担当ごとにファイル、ひな形、担当外の扱いを決める |
| 作る役と評価する役を分ける | [Anthropic: Harness design](https://www.anthropic.com/engineering/harness-design-long-running-apps) | 検閲役は成果物を編集できない |
| 計画の段階で技術の細部を決めない | 同上 | architecture-analyst は実現性と制約だけを調べる |
| 観点ごとに分けて判定し、情報が足りなければ「判断できない」と言わせる | [Anthropic: Demystifying evals](https://www.anthropic.com/engineering/demystifying-evals-for-ai-agents) | 照合と総合評価を別の役にし、3 択で判定する |
| 点数より合否で判定する | [OpenAI: Evaluation best practices](https://developers.openai.com/api/docs/guides/evaluation-best-practices) | 点数を付けない |
| エージェント同士で審査を回し、判断が必要なときだけ人に上げる。失敗の回数に上限を設ける | [OpenAI: Harness engineering](https://openai.com/index/harness-engineering/)、A practical guide to building agents | AI の審査後に承認を求める。差戻し 3 回で人に渡す |
| 作る前に質問させ、前提を疑わせる | [OpenAI: Codex best practices](https://learn.chatgpt.com/guides/best-practices)、[Claude Code: Best practices](https://code.claude.com/docs/en/best-practices) | 質問をまとめて聞き、残りは仮定として示す |
| 質問は影響の大きいものに絞り、推奨案を付ける | [GitHub Spec Kit](https://github.com/github/spec-kit/tree/main/templates/commands) | 一度に 4 問以内。優先順位も参考にした |
| 要件の文型をそろえる | [EARS](https://alistairmavin.com/ears/) | 受入基準の書き方 (通常、状態、異常) |
| 非機能要件を分類で漏れなく見る | [IPA 非機能要求グレード](https://www.ipa.go.jp/archive/digital/iot-en-ci/jyouryuu/hikinou/ent03-b.html)、ISO/IEC 25010:2023 | 6 大項目に「使いやすさ・安全性」を足した 7 分類 |

## 注意して使っている点

- OpenAI の Harness engineering は、コードの審査の事例です。要件への適用は、このハーネスでの応用です。
- Anthropic は、複数エージェントの構成がチャットの約 15 倍のトークンを使うと報告しています (調査用途での値)。
- AI による要件レビューは誤検出が多いとする[研究](https://arxiv.org/pdf/2408.10886)があります (小規模な 2 件での評価)。そのため、差戻しの条件を「作るものか合否が変わる指摘」に限り、最後の承認は人に残しています。
- ISO/IEC/IEEE 29148 と ISO/IEC 25010 の本文は有償のため読んでいません。公開部分と二次資料を参考にしました。IPA の 2018 年版の項目一覧も開いていません。

## 効果の確かめ方

- 設計以降で `reopen requirements` や「ユーザーの判断が必要」が起きた回数を見る。多ければ、その論点を担当の検討項目に足す。
- 一度も役に立つ指摘をしなかった役は、外すことを検討する。`harness/policy.json` と手順書から除けばよい。

## 試験の記録 (2026-12-26)

見本の要件 (`requirements/sample-expense.md`) で、各エージェントの指示文を汎用エージェントに読ませて動かしました。専用エージェントとしての起動と、フックを含む `/dev` の通しは未確認です。

| 試験 | 結果 |
|---|---|
| 分析から統合まで | 5 項目の要件から、質問 4 件、要件 11 件、受入基準 60 件を作成。機械検査に合格 |
| 照合役に、誤りを 4 件混ぜた写しを渡す | 4 件とも指摘。余計な差戻し理由は 0 件 |
| 総合評価役に、誤りを 2 件混ぜた写しを渡す | 2 件とも指摘。余計な差戻し理由は 0 件 |
| 誤りを混ぜていない版 | 照合役は承認。総合評価役は、AI が実行できない受入基準と、試験用の仮の回答を理由に差戻し。前者は指示文に反映した |

混ぜた誤りは、いずれも機械検査を通るものです。1 種類の要件で各 1 回の試験なので、検出率の保証にはなりません。
要件工程 1 回分は、約 55 万トークン、質問の待ち時間を除いて約 7 分でした (エージェント 8 回分の合計)。
