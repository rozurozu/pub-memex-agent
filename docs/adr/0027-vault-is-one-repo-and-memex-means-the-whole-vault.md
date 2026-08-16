# 27. vault 全体を1リポジトリにし、`memex` は vault 全体を指す

**ADR 0008 を棄却する。**

Obsidian vault のルート全体を1つの git リポジトリにし、その中に `thoughts/`（旧 memex）と
`llmwiki/`（ADR 0031）を並べる。あわせて **`memex` という名前が指す対象を vault 全体に格上げ**し、
Hermes が書く領域は `thoughts/` に格下げする。

```
~/Obsidian/          ← memex。git repo はここに1つだけ
├── AGENTS.md        ← 各ディレクトリの説明（ADR 0032）
├── TAGS.md          ← タグ語彙。vault 全体で共有（ADR 0028）
├── thoughts/        ← Hermes が書く。旧 memex リポジトリの中身
└── llmwiki/         ← MacBook のエージェントが書く（ADR 0031）
```

Bush の Memex は「個人の記憶を拡張し、連想でたどる外部記憶装置」であり、**3つ揃った状態の
vault 全体**がそれに当たる。自分の思考だけを指す名前ではない。

**エージェント側の名前は据え置く。** リポジトリ `memex-agent`、コンテナ `memex`、マウント先
`/opt/memex`、`memex-sync.sh` はすべてそのまま。`memex-agent` は「memex を運用するエージェント」
と読めて矛盾せず、`memex-sync.sh` は vault ルート全体をコミットするようになるので、名前としては
むしろ以前より正確になる。

## ADR 0008 の根拠が3つとも崩れた経緯

**この節が本 ADR の主目的である。** 分離案は説得力のある3つの根拠で支えられていたので、
それが順に崩れた過程を残しておかないと、同じ理由で必ず再提案される。

1. **「書き手が2人になる問題」— ADR 0012 で失効済み。** MacBook からの編集禁止を外し、
   Hermes 側を `pull --rebase && push` にすると決めた時点で、書き手が2人になることは既に
   許容されていた。「同一リポジトリだと Mac 側からの push が必要になり pull only が崩れる」
   という却下理由も、pull only 自体が 0012 で失効している。

2. **「中核が埋もれる問題」— 成立しない。** Hermes の入力は Discord → `raw/` →
   `考えていること/` `決めたこと/` のパイプラインに閉じている。繰り返し検出の材料は `raw/` と
   SOUL.md に明記されており、HOME.md の「最近考えていること」の材料は `考えていること/` の
   ノートである。**入り口が違うので、隣のディレクトリに何を置いても混ざらない。**
   0008 が挙げた「Docker について今週5回」という例がそのまま取り違えを示している——技術メモを
   5回書いても `raw/` には1件も入らず、Hermes がそれを「5回」と数えるには vault 全体を走査して
   集計する処理が要るが、そんな処理は設計のどこにもない。

3. **「構造で到達不能にするほうが強い」— 守る対象がなければ意味がない。** これは 2 を規約なしで
   保証するための手段だった。加えて `HERMES_WRITE_SAFE_ROOT` は `write_file` / `patch` /
   `delete_path` / `move_file` の4ツールにしか効かず、**terminal は素通りする**
   （`docs/hermes-notes.md`）。Hermes は `/opt/bin/*.sh` を terminal で叩く設計なので、
   「構造で書き込みを塞ぐ」は元から不完全だった。そして全部 git なので、誤って書かれても
   revert で戻る。**回復不能な破綻は起きない。**

## 却下した案

- **分離を維持し、Obsidian Git の Custom base path で `thoughts/` だけ同期する** — 技術的には
  動く（base path は vault 内のサブディレクトリをリポジトリとして指定できる。複数指定が
  できないだけで、必要なのは1つだった）。しかし統合しない理由が消えた後では、リポジトリを
  2つ管理する複雑さだけが残る。
- **vault ルートを別名（`obsidian-vault` 等）にし、`memex` を `thoughts/` の旧称として捨てる** —
  Memex の原義は連想でたどる外部記憶であって、思考の記録だけを指さない。名前を降格させると
  ADR 0007 の目的文言も分割することになる。
- **`memex-agent` を `thoughts-agent` に改称する** — 名前は `memex-agent` / `memex` /
  `/opt/memex` / `DEPLOY_DIR` / runner ディレクトリ / `memex-backup.service` /
  `memex-sync.sh` / `memex-last-notified` に散っており、稼働中の本番を止めて再デプロイ・
  runner 再登録・systemd 再導入をやり直す費用に見合う利益がない。
- **submodule で vault ルートを1リポジトリにまとめる** — ADR 0002 / 0008 で却下済み。
  Hermes の日次自動コミットとの相性が悪い。統合すれば submodule 自体が不要になる。
