# 33. エージェントの手順は `.skills/` に置き、各エージェントのディレクトリから参照する

`SKILL.md` は Claude Code と Codex で共通のフォーマットで、それぞれ**プロジェクトルート**の
`.claude/skills/` と `.codex/skills/` を読む。同じ手順を両方で使いたいので、**実体を
`.skills/` に1つ置き、両方からポインタで参照する**（ADR 0032 の `CLAUDE.md` → `AGENTS.md` と
同じ形）。

```
vault/
├── .skills/llmwiki-ingest.md               ← 手順の実体
├── .claude/skills/llmwiki-ingest/SKILL.md  ← frontmatter + 「.skills/… を読め」
└── .codex/skills/llmwiki-ingest/SKILL.md   ← 同じ内容
```

ポインタ側に重複するのは frontmatter の `name` と `description` だけ。**`description` は
skill が発動する条件そのもの**（常時ロードされる context pointer）なので、両方に必要になる。

**置き場は vault ルート。** どちらのエージェントもプロジェクトルート基準で探すので、
`llmwiki/` の下に置いても、vault ルートから起動する限り読まれない（ADR 0032）。

## `AGENTS.md` と skill の分担

| | 持つもの |
|---|---|
| `AGENTS.md` | **何を守るか** — 構成・書き込み境界・リンク規約・frontmatter |
| skill | **どうやるか** — 実行手順。呼ばれたときだけロードされる |

`AGENTS.md` は常時ロードされるので、手順まで書くと膨らむ。手順は必要なときだけ読めばよい。

## 却下した案

- **`.codex/skills` を `.claude/skills` へのシンボリックリンクにする** — Obsidian が symlink を
  強く非推奨としており（ADR 0032）、加えて **Obsidian Git（isomorphic-git）が symlink を
  正しく扱えるか確認できていない**。pull のたびに壊れる可能性を取る価値がない。
  `.` 始まりのディレクトリは Obsidian がスキャンしないので実害は小さいと見込めるが、
  **見込みで壊れ方を賭ける必要がない**。
- **両方に完全な実体を置く** — 片方だけ直す事故が必ず起きる。
- **`.claude/skills/` だけに置く** — Codex で vault を開いたときに使えない。**フォーマットが
  共通である以上、片方に寄せる理由がない。**
- **手順を `llmwiki/AGENTS.md` に書き続ける**（skill を作らない） — 常時ロードされる文書に
  実行手順まで積むと膨らむ。ingest は1つのソースで 10〜15 ページを触る重い手順なので、
  ここが最初に肥大化する。
