# 24. rw マウントが2つある事実を HERMES_WRITE_SAFE_ROOT に書く

> **`/opt/memex` が指すものが [ADR 0027](0027-vault-is-one-repo-and-memex-means-the-whole-vault.md)
> / [0028](0028-writes-are-separated-reads-are-unified.md) で変わった。** vault ルート全体を
> マウントするようになり、Hermes が書くのはその中の `thoughts/` と `TAGS.md` だけになる。
> **宣言値は `/opt/data:/opt/memex` のままでよい**（rw マウントと一対一に対応させる、という
> 本 ADR の原則を守るため）。**書く範囲を絞るのはこの機構の仕事ではなく SOUL.md の仕事**で、
> それは下記のとおり4ツールにしか効かず terminal が素通りする以上、ここで絞っても保護にならない。

`HERMES_WRITE_SAFE_ROOT` は「書き込みが許される可変領域の宣言」で、イメージの既定は `/opt/data`
だけ（名前に反して「安全な場所」の指定ではない。根拠は `docs/hermes-notes.md`）。memex は rw の
bind mount が `/opt/data` と `/opt/memex` の2つあるので、compose.yml で両方を宣言する。
上書きしないと vault への `write_file` / `patch` / `delete` / `move` が全部 deny され、23:00 の
振り分けも 27:00 の HOME.md 再生成も動かない。

値は rw マウントと一対一に対応させる。`/opt/bin` は `:ro` なので入れない（ADR 0022）。
**ノートをどこに書くかはここで決めない。** それは SOUL.md の仕事。

## 却下した案

- **vault を `/opt/data` 配下へ移す**（上書き自体が不要になる） — 入れ子 bind mount になる上、
  `prompts/SOUL.md` / `config/cron/jobs.md` / `scripts/agent/*.sh` / `Makefile` に散った
  `/opt/memex` が追随できない（プロンプトは変数展開できない）。compose.yml 冒頭の
  「data = 失うと痛い / vault = clone し直せる」の役割分離と、それを根拠にした backup.sh の
  対象範囲（data だけ）も崩れる。
- **ガードを無効化する（空文字を渡す）** — 判定ごとスキップされる。「境界はコンテナ」という
  ADR 0022 の思想には合うが、それだとイメージが `/opt/hermes` を守っている意味が消える。
  コンテナ FS への書き込みは `make up` の再作成で黙って消えるので、事故が起きても見つからない。
- **`/opt/memex` だけにする**（`/opt/data` を外す） — 「ノートを誤って data 配下に書いても git に
  乗らず消える」のを防げると考えたが、間違い。①この判定を通るのは4ツールだけで、terminal・
  memory ツール・`skill_manage` は素通りする。6経路のうち4つしか塞げないものを保護と呼べない。
  ②データ配置の方針を封じ込め用の機構で表現することになり、「エージェント自身の home は
  書き込み先として不正」という趣旨と逆の宣言になる。上流既定より狭いのも、壊れるとしたら
  列挙できていない経路で壊れるという意味で悪い。
