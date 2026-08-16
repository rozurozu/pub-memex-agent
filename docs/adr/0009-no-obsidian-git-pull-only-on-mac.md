# 9. Mac 側は Obsidian Git を使わず、pull だけで同期する

> **一部が [ADR 0012](0012-allow-manual-edits-and-rebase-push.md) で置き換えられた。**
> 「pull だけ」は失効し、Hermes 側は `pull --rebase && push` になった。
> 「Obsidian Git を使わない」という結論と、その根拠（複数リポジトリ非対応）は維持される。
> 本文中の「Mac 側」は ADR 0012 で **MacBook**（閲覧）/ **Mac mini**（Hermes）に書き分けられた。

> **⚠️ 残りも [ADR 0030](0030-sync-is-obsidian-git-commit-and-sync.md) で置き換えられた。**
> 「Obsidian Git を使わない」の根拠だった複数リポジトリ非対応は、vault を1リポジトリにした
> （ADR 0027）ことで効かなくなった。**Obsidian Git を使う。** launchd の定期 pull は廃案
> （plist は書かれないまま終わった）。

Obsidian Git プラグインは「1 vault = 1 リポジトリ」前提で、サブフォルダに置いた複数の独立した
リポジトリを別々に同期する機能はない（feature request #703 は未対応のまま open）。submodule
サポートはあるが、ADR 0002 で却下済み。

代わりに Mac 側で `git -C ~/Obsidian/memex pull` を launchd で定期実行する。

これは妥協ではなく、**むしろ望ましい**。Obsidian Git には自動コミット・自動プッシュ機能があり、
memex に対して有効にすると「Obsidian 側が memex に書き戻す」経路ができて、ADR 0001 の pull only
が壊れる。**プラグインを入れないこと自体が read-only の担保**になる —— ADR 0008 と同じく、
規約で禁止するのではなく構造で到達不能にする。

勉強ノートリポジトリのほうは Mac 側が書き手なので、Claude Code なり手動なりで commit・push する。
Hermes が触らないので衝突しない。

## 却下した案

- **Obsidian Git プラグインを使う** — 複数リポジトリに非対応。加えて自動プッシュが memex の
  read-only を壊す。
- **submodule で vault ルートを1リポジトリにまとめる** — ADR 0002 で却下済み（Hermes の日次
  自動コミットとの相性が悪い）。
- **vault を分けて memex 専用 vault を作る** — ADR 0008 で却下済み（人間の使い勝手が落ちる）。
