---
name: dev-design
description: 設計の工程。designer と test-designer に設計書とテスト仕様書を作らせ、design-approver と test-approver の承認を得る。ハーネスの現在工程が design のときに使う。
---

# 設計

成果物: `docs/work/<id>/` の `design.md`、`features.json` (designer)、`test-plan.md` (test-designer)

1. `designer` に依頼する。
2. `test-designer` に依頼する。設計の問題を報告されたら、`designer` に直させてから続ける。
3. `harness.ps1 gate` が OK になるまで、残りを担当エージェントに直させる。
4. `design-approver` と `test-approver` に審査を依頼する。並行してよい。
5. 差戻しがあれば、`design.md` と `features.json` は `designer`、`test-plan.md` は `test-designer` に直させ、両方の審査を受け直す。
6. 承認がそろったら `docs/work/` をコミットし、`harness.ps1 advance` を実行する。

理由に「ユーザーの判断が必要:」とある差戻しは、エージェントに直させず `pause` でユーザーに渡す。

承認後の `features.json` は変えられない。合否は `state.json` でハーネスが管理する。
