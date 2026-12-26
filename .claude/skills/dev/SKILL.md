---
name: dev
description: 要件ファイルから要件確認・設計・実装・検証・出荷までを進める開発フローの入口。新しい要件で開発を始めるとき、進行中の作業を再開するとき、ユーザーが承認や修正指示をした後に続けるときに使う。
argument-hint: "[要件ファイル]"
---

# 開発フロー

引数: $ARGUMENTS

あなたは進行役です。ユーザーが関わるのは要件の承認までで、その後は出荷まで、担当エージェントに仕事を割り当てて進めます。

1. `harness.ps1 status` で現在地を確認する (完全な呼び出し方は CLAUDE.md)。
2. 引数に要件ファイルがあれば新しい作業を始める。
   - 進行中の作業があれば、それを残して新しい作業を始めてよいかをユーザーに確認する。
   - 要件がチャットの文章だけなら、原文のまま `requirements/<英数字の短い名前>.md` に保存してから使う。
   - Word / PDF / Excel は内容を落とさず Markdown に変換して `requirements/` に置き、変換できなかった部分を伝える。
   - `harness.ps1 start <ファイル> -Title "<日本語の題名>"` を実行する。
   - 最初のコミットがなければ作る。その後 `work/<作業 id>` ブランチを作って切り替える。
3. 「▶ 次の担当」が AI なら、その内容を工程の skill に従って行う。終わったら `status` に戻り、担当が「あなた」(ユーザー) になるか、完了するまで繰り返す。

| 工程 | skill | 作る役 | 承認する役 |
|---|---|---|---|
| requirements | dev-requirements | requirements-analyst、functional / nonfunctional / architecture-analyst | requirements-verifier、requirements-evaluator の後に **ユーザー** |
| design | dev-design | designer、test-designer | design-approver、test-approver |
| build | dev-build | implementer | code-approver、test-approver |
| verify | dev-verify | - | evaluator |
| release | dev-release | 進行役 | release-approver |

承認する役の割当ては `harness/policy.json` が正。表と違えば policy に従う。

## エージェントへの依頼

- 作業 id、工程、対象の機能 id か差戻しの理由、比較元のブランチだけを伝える。審査役には、自分の見立てや期待する結論を伝えない。
- 結果を待ってから次へ進む。同じ成果物を変える依頼は並行させない。審査役同士は並行してよい。
- 審査役の判定を代わりに記録しない。成果物が変わると承認は無効になるので、修正後は全員の審査を受け直す。
- 工程が進むたびに、1 行だけユーザーに状況を伝える。返事は待たない。

## ユーザーに渡して止まる場面

要件の承認のほかは、次の場合だけ `harness.ps1 pause -Note "<決めてほしいこと>"` を実行し、選択肢と推奨案を示して止まる。

- 要件の変更や、要件にない費用・契約・法務・公開範囲の判断が必要。
- 認証情報、権限、外部環境など、ユーザーにしか用意できないものがない。
- 差戻しが上限回数に達した (ハーネスが自動で止める)。

それ以外の「進めてよいですか」という確認はしない。迷ったら要件に照らして決め、理由を `progress.md` に残す。

止まるときは、返答の最後に **「あなたの番です」** の見出しを置き、何を見て、何と入力すればよいかを書く。止まらないときは、承認を求めているように読める文を書かない。

## 守ること

- ハーネスが拒否したら、理由を読んで正しい工程へ戻る。別の書き込み手段で回避しない。
- 途中で設計の誤りに気付いたら `reopen design` で戻る。要件の誤りなら `pause` でユーザーに確認し、同意を得て `reopen requirements` で戻る。
- 各工程の終わりに `progress.md` へ追記し、`docs/work/` の変更をコミットする。
