# 30. MacBook 側の同期は Obsidian Git の commit-and-sync に一本化する

**ADR 0009 を置き換える。** 0009 が Obsidian Git を却下した根拠は「1 vault = 1 リポジトリ前提で、
サブフォルダの複数リポジトリを別々に同期できない」（feature request #703 が未対応）だったが、
vault を1リポジトリにした（ADR 0027）ので、この制約が効かなくなった。

MacBook 側は Obsidian Git に任せる。

- **commit と push はタイマーを分ける**（"Split automatic commit and push" を ON =
  `differentIntervalCommitAndPush`）。設定画面の項目名も分割時のもので読むこと
- **Auto commit interval = 15分**、かつ **"Auto commit after stopping file edits" を有効**に
  する。最後の編集から15分静かになってからコミットされる
- **Auto push interval = 15分。** ⚠ **編集停止条件は commit にしか効かない。** push は
  素直に15分ごとに走るが、コミットが無ければ何も出て行かないので下の要件は壊れない
- **Auto pull interval = 15分**（`autoPullOnBoot` は false）。受け取り側も自動化する。
  こちらにも編集停止条件は効かないので、**編集中でも15分ごとに pull が走る**
- **エージェントは git を叩かない。** commit も push もしない
- **`.obsidian/workspace.json` だけ gitignore する。** プラグイン設定とテーマは追跡する

0009 / 0012 が想定していた **launchd の定期 `git pull` は不要になった**（plist は未実装のまま
廃案）。

## 編集停止条件が必須である理由

`docs/llm-wiki-pattern.md` は「1つのソースが 10〜15 ページを触る」と書いている。間隔だけを設定すると
**ingest の途中でタイマーが発火し、中途半端な状態がコミットされる**。編集停止から15分という
条件を付ければ、LLM のツール実行間隔（数秒〜数十秒）ではタイマーが走らない。

代償として **git log が `vault backup: {{date}}` 形式の定型メッセージ列になり、作業履歴として
読めなくなる**。これは `llmwiki/<テーマ>/log.md` が引き受ける（`docs/llm-wiki-pattern.md` は元々ログを
wiki 内に持つ設計）。`thoughts/` 側は Hermes が意味のあるメッセージでコミットするので影響しない。

## 却下した案

- **pull だけ自動化し、commit と push はエージェントに持たせる** — `Auto pull interval` は
  独立して存在するので pull 単独の自動化自体はできる（実際、上のとおり有効にしている）。
  却下したのは**書き込み側をエージェントに残すこと**のほう。commit を Hermes に持たせると
  下の「エージェントと Obsidian Git を併用する」と同じ問題（履歴の二重化・`index.lock` の
  取り合い）が、MacBook 側の編集分だけそのまま出る。
- **launchd で定期 pull する**（ADR 0009 / 0012 の想定） — Obsidian Git が使えるなら plist を
  書く理由がない。認証（GUI セッション外から credential が引けない）・PATH が最小・dirty
  working tree で静かに失敗する、という落とし穴も一緒に消える。
- **エージェントと Obsidian Git を併用する** — 履歴が二重になり、`index.lock` を取り合う。
  どちらがコミットしたか読めない履歴になる。
- **Obsidian Git を使わず、pull も含めて全部エージェントに頼む** — 「同期を意識したくない」
  という要件を満たさない。受け取り側だけでも自動化する価値が大きい。
- **`.obsidian/` を丸ごと gitignore する** — 一度そう決めて実行したが、**間違いだった**。
  ①開くたびに変わるのは `workspace.json` だけなので、タイマーを無駄に叩く問題はそれ1つ
  外せば解決する ②プラグイン本体ごと追跡しておけば、**マシンが飛んでも vault を clone する
  だけで環境が戻る**（vault は GitHub にあるので設定も一緒に守れる）③**致命的なのは、
  追跡から外すと他のクローンでは「削除」になること。** 運用機が pull した瞬間に
  `.obsidian/plugins/obsidian-git/main.js` まで消え、**同期の仕組みそのものが止まる。**
  「1台なので共有する相手がいない」という理由で判断したが、共有ではなく**バックアップ**
  としての価値を見ていなかった。
