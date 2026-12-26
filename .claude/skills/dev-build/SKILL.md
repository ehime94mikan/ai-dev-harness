---
name: dev-build
description: 実装の工程。implementer に機能を一つずつ作らせ、code-approver と test-approver の承認を得る。ハーネスの現在工程が build のときに使う。
---

# 実装

1. 差戻し理由がある機能を最優先し、次に `features.json` の順で、未実装のものを一つ選ぶ。
2. `implementer` を新しく起動し、その機能だけを依頼する。前の機能の会話は引き継がない。
3. `harness.ps1 status` で実装済みになったことを確かめ、次の機能へ進む。複数の implementer を同時に動かさない。
4. 全機能が終わり `harness.ps1 gate` が OK になったら、`code-approver` と `test-approver` に審査を依頼する。並行してよい。
5. 差戻しがあれば `implementer` に指摘を直させる。直したら `harness.ps1 verify` をやり直し、両方の審査を受け直す。
6. 承認がそろったら `harness.ps1 advance` を実行する。

implementer が設計の誤りを報告したら、内容を確かめて `harness.ps1 reopen design -Note <理由>` で戻る。
