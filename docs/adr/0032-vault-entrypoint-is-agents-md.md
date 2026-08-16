# 32. vault の入口は `AGENTS.md` にし、`CLAUDE.md` は import 1行にする

MacBook のエージェントは **vault root を起点に立ち上げる**ので、各ディレクトリの性質と
**書き込み境界**（ADR 0028）を root の `AGENTS.md` に書く。`CLAUDE.md` には `@AGENTS.md` の
1行だけを置く。

```
AGENTS.md    実体。ディレクトリの役割・書き込み境界・git を叩かないこと（ADR 0030）・
             ページを動かしたらリンクを直すこと（ADR 0029）
CLAUDE.md    @AGENTS.md   ← この1行のみ
```

Claude Code は **`AGENTS.md` をネイティブに読まない**（2026年7月時点）。実体を `AGENTS.md` に
置いておけば、将来 Codex など別のエージェントを vault で使うときに何も直さずに済む。

`AGENTS.md` には **「`thoughts/` の書き手は Hermes であり、その憲法は `prompts/SOUL.md`
（memex-agent リポジトリ側）である」**と明記する。Hermes も vault ルートをマウントするので
この `AGENTS.md` を読めてしまい、書いておかないと2つの憲法が競合する。

llmwiki の運用規約（ingest / query / lint の手順、ページ形式）は `llmwiki/AGENTS.md` に分ける。
`docs/llm-wiki-pattern.md` が言うとおり schema は運用しながら co-evolve して膨らむので、root の入口は
薄く保つ。

## 却下した案

- **`CLAUDE.md` を `AGENTS.md` へのシンボリックリンクにする**（Anthropic 公式の回避策の1つ） —
  Obsidian は symlink を**強く非推奨**としており（データ消失・破損・クラッシュのリスク）、
  さらに **vault 内のフォルダから同じ vault 内へ向く symlink は無視される**仕様。まさにこの形
  なので、機能しない。
- **`CLAUDE.md` を実体にし、`AGENTS.md` を作らない** — 動くが、別のエージェントを使うときに
  書き直しになる。import 1行のコストのほうが安い。
- **両方に同じ内容を書く** — 必ず片方が腐る。
- **root の `AGENTS.md` に llmwiki の運用規約まで全部書く** — schema は育つ前提のドキュメント
  なので、入口が肥大化して「各ディレクトリの説明」が埋もれる。
