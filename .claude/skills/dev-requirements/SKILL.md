---
name: dev-requirements
description: 要件確認の工程。分析担当、機能・非機能・アーキテクチャの専門担当、2 人の検閲役で要件を固め、AI の審査に通ったものだけをユーザーの承認に回す。ハーネスの現在工程が requirements のときに使う。
---

# 要件確認

ユーザーが確認する機会は原則ここだけで、承認後は PR の作成まで自動で進む。後で聞きそうなことは、ここで聞き切る。

## 手順

1. **分析**: `requirements-analyst` に「段階 1: 分析」を依頼する。
2. **専門検討**: `analysis.md` の規模が「標準」なら、`harness/templates/` の `req-functional.md`、`req-nonfunctional.md`、`req-architecture.md` を作業フォルダにコピーし、`functional-analyst`、`nonfunctional-analyst`、`architecture-analyst` を並行して起動する。「小」なら省く。
3. **統合**: `requirements-analyst` に「段階 2: 統合」を依頼する。
4. **質問**: 残った質問を AskUserQuestion でまとめて聞く。一度に 4 問以内、推奨案を先頭に置く。追加で聞くのは、回答で新しい論点が生まれたときだけにする。回答は言い換えずに `requirements-analyst` へ渡し、「段階 3」を依頼する。
5. **検閲 1 (照合)**: `harness.ps1 gate` が OK になったら、`requirements-verifier` に審査を依頼する。
6. **検閲 2 (総合評価)**: 照合に通ったら、`requirements-evaluator` に審査を依頼する。
7. **承認**: 両方に通ったら、下の形でユーザーに承認を求める。

依頼では、作業 id と段階だけを伝える。審査役には、自分の見立てや前の議論を伝えない。

## 差戻し

- `requirements-analyst` に直させ、両方の審査を受け直す。要件が変わると、前の承認は無効になる。
- 理由がユーザーにしか答えられないことなら、直させる前に AskUserQuestion で聞く。
- 3 回差し戻されたら、ハーネスが止める。対立している点と選択肢をユーザーに示す。

## 承認の求め方

AI の審査が済むまで、承認を求めない。返答の最後を次の形にする。所見は `harness.ps1 status` に出る requirements-evaluator の文を、変えずに載せる。

> ## あなたの番です: 要件の承認
> 確認するもの: `requirements.md` へのリンク
>
> **総合評価の所見**
> (requirements-evaluator の所見)
>
> よければ `承認` と入力してください。承認後は PR の作成まで自動で進みます。直す場合は、修正点をそのまま書いてください。

ユーザーから修正点が来たら、原文のまま「質問と回答」に Q として残させ、手順 4 の後半から進める。
