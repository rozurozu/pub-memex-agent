# 2. 設定リポジトリと vault リポジトリを分け、vault は GitHub private に置く

> **`memex` が指す範囲が [ADR 0027](0027-vault-is-one-repo-and-memex-means-the-whole-vault.md)
> で広がった。** vault リポジトリは Obsidian vault のルート全体になり、Hermes が書く領域は
> その中の `thoughts/` に下がった。**設定と vault を分けるという決定自体は維持される。**
> 「Obsidian 側は pull only」は ADR 0012 で失効済み。

Hermes の設定・運用（`memex-agent`）と、思考データの Markdown（`memex`）を別リポジトリにする。
vault は Hermes が毎日自動コミットするため、同居させると設定変更の履歴がその中に埋もれ、CI も
無駄に回る。より本質的な理由として、**vault は Hermes より長生きする** —— エージェントを
乗り換えても Markdown は残るので、思考データを特定の実装に紐付けない。

リモートは GitHub の private リポジトリ。Hermes は Mac mini 2011 で動き、Obsidian は Mac 本体で
読むだけ（[[0001-obsidian-readonly-viewer-on-mac]]）なので、git は次の2つを兼ねる。

- Mac mini → Mac 本体の同期（Hermes が push、Obsidian 側は pull only。衝突は原理的に起きない）
- 日次 Discord 通知の差分検出。「昨日から何が変わったか」は `git diff` で機械的に取る。
  LLM に「何を変えた？」と聞くのは、忘れる・盛る・日によってブレるため採らない

`HOME.md` はデータであって設定なので `memex` 側。`docs/adr/` は `memex-agent` 側。

## 名前の由来

`memex` は Vannevar Bush が 1945 年の "As We May Think" で構想した、個人の記憶を拡張し
連想でたどる外部記憶装置。このシステムがやろうとしていることそのもの。

## 却下した案

- **1リポジトリに同居させる** — vault の日次自動コミットに設定変更の履歴が埋もれ、`git log` が
  使えなくなる。CI が毎日無駄に走る。Obsidian の vault に `compose.yml` や `scripts/` が混ざる。
  公開範囲を独立に選べなくなる。
- **Mac mini 上の bare repo で LAN 内に閉じる** — 思考データが外に出ない利点はあるが、
  Mac mini 2011 が死んだら全滅するため別途バックアップが必須になる。GitHub private なら
  リモートバックアップを兼ねられる。
- **LAN の bare repo を正として GitHub にも push する** — 結局 GitHub に全部上がるので
  プライバシー上の利点がなく、運用だけ複雑になる。
- **`nerdmind-agent` / `nerdmind-vault`** — 既存の `nerdhealth-agent` と揃い、health（身体）/
  mind（思考）の境界が名前に出る利点があったが、`nerd` プレフィックスに縛られる。
- **`mind` / `home`** — 一般名詞すぎて検索性が低い。`home` は `$HOME` と紛らわしい。
