# memex-agent

`memex`（自分の外部記憶 = Obsidian vault 全体）のうち、**`thoughts/` を書く** Hermes
エージェントの設定・運用リポジトリ。vault そのものは別リポジトリ [`memex`](../memex) に
ある（ADR 0002 / 0027）。

vault には `llmwiki/`（MacBook のエージェントが書く）も同居しているが、**Hermes は読むだけで
書かない**（ADR 0028）。以下の「目的」は `thoughts/` の目的である。

## 目的

**自分で考えたこと・決めたことを忘れないこと。**

その場では重要だと思って考えているのに、翌日には忘れている。自分で毎日整理・振り返りをする
仕組みは昔から続かない。だから、記憶と整理を自分の意志に依存させない。

人間に残す習慣は「思ったことを Discord に投げる」だけにする。整理・分類・関連付け・再提示は
エージェントに任せる。

そして**保存するだけでは目的を果たさない**。過去の自分の思考が、**現在の自分に戻ってくる**
ところまでが目的である。

### これは何ではないか

- **タスク管理ではない。** 何かを達成させるための仕組みではない
- **日記ではない。** 毎日書くこと自体に意味はない
- **習慣トラッカーではない。** 進捗を追わない。達成の判定は本人の自己申告だけ
- **整理されたリポジトリを作ることではない。** 整理は手段であって成果物ではない

## 1日のリズム

| 時刻 | すること |
|---|---|
| 随時 | Discord に投げたものを `raw/` に追記（リアクションだけ返す） |
| **23:00** | 振り分けてファイルに書き、「これはこっち」と報告 |
| **27:00**（03:00） | 締め。未返信は承認扱い。HOME.md 再生成 → コミット → push |
| **08:00** | HOME.md 全文 + 前日からの変更点を Discord へ |
| 日曜 23:30 | 壊れリンク検査 / 対話モードの軽いリマインド / ピンの棚卸し |

## 構成

Hermes 本体は `nousresearch/hermes-agent` の Docker イメージ。このリポジトリが管理するのは
それを動かす設定のみ。同じ構成の先行例として `nerdhealth-agent`（健康コーチ）がある。
**役割の境界は、nerdhealth が「身体と行動」、memex が「思考と価値観」**。

```
prompts/SOUL.md      Hermes の憲法。Hermes 自身は書き換えない
config/config.yaml   モデル設定（Sakana Fugu）。種として ./data へコピーされる
config/cron/         cron のプロンプト（*.txt が正本）。1日のリズムはここで決まる
scripts/             ホストで叩く運用スクリプト
scripts/agent/       ★ Hermes がコンテナ内で叩くスクリプト。/opt/bin に read-only マウント
compose.yml          マウント3つ（./data / scripts/agent / vault）
docs/adr/            決定の記録。却下した案も残してある
```

コンテナ内のパス。

| ホスト | コンテナ | 中身 |
|---|---|---|
| `./data` | `/opt/data` | Hermes の状態・秘密・cron。git 管理しない。**失うと痛い** |
| `./scripts/agent` | `/opt/bin` (ro) | 同期と差分取得のスクリプト（ADR 0022） |
| `$VAULT_DIR` | `/opt/memex` | **vault ルート**の作業コピー。Hermes が書くのは `thoughts/` と `TAGS.md` だけ（ADR 0028）。GitHub が正本なので失っても clone し直せる |

## セットアップ

**→ 手順は [`docs/setup.md`](docs/setup.md) に全部ある。** OS の準備・Discord の Bot 作成・
cron 登録・self-hosted runner まで含めたチェックリスト。

前提: Linux + Docker（`systemd`・`iptables` を使うので macOS では一部が動かない）。
中核だけ抜き出すとこうなる。

```sh
cp host.env.example host.env
$EDITOR host.env       # VAULT_DIR / VAULT_REMOTE / BACKUP_DIR を実値に
make init              # バックアップ先作成 → data/ へ種をコピー
$EDITOR data/.env      # OPENAI_API_KEY / GITHUB_TOKEN / DISCORD_* を実値に

make vault-init        # vault を clone（この時点ではホスト所有）
make up                # 起動
make vault-init        # ★ 2回目。vault の所有者をコンテナ uid に合わせる
make vault-check       # Hermes の uid で本当に書けるか確認（ADR 0035）
make sync-check        # コンテナから vault の git が見えるか確認
```

> ⚠️ **コンテナには `docker exec` で直接入らないこと。** 既定で **root** で入るため
> （s6 が降格させるのは起動時の本体プロセスだけ）、root のまま `hermes` や `git` を
> 動かすと **vault が root 所有で汚れ、本体の Hermes が書けなくなる**。`make` の各
> ターゲットは `-u` を付けて Hermes の uid に降りる（ADR 0035）。

**`hermes setup`（対話ウィザード）は使わない**（ADR 0023）。ウィザードが書く `.env` と
`config.yaml` は、どちらも `make init` が種から置いている。

そのあと Discord で `/sethome` を打ち、cron を4本登録する。

```sh
make cron-install      # 1日のリズムを登録（正本は config/cron/*.txt）
make cron-list         # 登録済み一覧
make sync-now          # 27:00 と同じ同期を今すぐ1回（⚠ 本当に commit & push される）
make logs              # ログ追従
```

### GitHub の認証

vault への push は **`memex` リポジトリだけに絞った fine-grained PAT** で行う（ADR 0021）。
`data/.env` の `GITHUB_TOKEN` に置く。**Expiration は No expiration**。発行時の設定は
`.env.example` に書いてある。

**classic PAT は使わない**（`repo` スコープがアカウントの全リポジトリに効くため）。

### バックアップ

対象は `./data` だけ。**vault はバックアップしない**——GitHub が正本で毎日 push している。

```sh
make backup            # 停止 → tar → 再開
make backup-timer      # 毎日 04:30 の systemd user timer を導入
make restore FILE=backups/memex-data-....tar.gz
```

### 安全境界

自分でスキルを書いて実行するエージェントなので、コンテナをサンドボックスとして扱う。

```sh
make subnet                              # subnet を確認
sudo make firewall SUBNET=172.19.0.0/16  # LAN/ホスト宛を DROP（公開インターネットは許可）
```

## 決定の記録

`docs/adr/` に全部ある。**却下した案とその理由も残してあるので、同じ案を再検討する前に
そちらを読むこと。**

| | |
|---|---|
| 0007 | **目的**（0027 で対象が `thoughts/` に絞られた） |
| 0001 | Obsidian は MacBook 限定のビューア（read-only の部分は 0012 で置き換え） |
| 0002 | 設定リポジトリと vault リポジトリの分離（vault の範囲は 0027 で拡大） |
| 0003 | このリポジトリを private にする理由（セルフホストランナー） |
| 0004 | Discord は投げ捨てが既定、対話モードは opt-in（セッション境界の部分は 0025 で置き換え） |
| 0005 | raw / derived の分離と書き込み規約（一部 0011 / 0014 / 0015 で置き換え） |
| 0006 | 日次通知の変更点は HOME.md の差分をそのまま全部出す |
| 0008 | ~~勉強ノートは別リポジトリ~~ **0027 で棄却** |
| 0009 | ~~Obsidian Git は使わない~~ **0030 で置き換え**（pull only の部分は 0012 で失効） |
| 0010 | 判定は Hermes・既定は承認（「状態はディレクトリ」は 0029 で切り直し / inbox は 0020 で失効） |
| 0011 | タグは領域と種類の2軸（語彙の範囲は 0028 で vault 全体に拡大） |
| 0012 | MacBook からの編集禁止を外し、`pull --rebase && push` にする |
| 0013 | 1日の区切りを 27:00 とする |
| 0014 | HOME.md の構成（inbox の部分は 0020 で失効） |
| 0015 | 週×トピックのスナップショット、まとめは永続化しない（リンクの書き方は 0029 で変更） |
| 0016 | 一般的な再提示は今は作らない |
| 0017 | コミットは 27:00 に1日1回（inbox の部分は 0020 で失効） |
| 0018 | ピンの解除は既定で「残す」 |
| 0019 | ~~リンクはファイル名のみ~~ **0029 で置き換え** |
| 0020 | inbox を廃止する |
| 0021 | GitHub 認証は memex に絞った fine-grained PAT |
| 0022 | Hermes の git 操作は read-only マウントしたスクリプトに固定する |
| 0023 | セットアップはウィザードではなくリポジトリの種で行う |
| 0024 | rw マウントが2つある事実を `HERMES_WRITE_SAFE_ROOT` に書く（`/opt/memex` の中身は 0027 で変化） |
| 0025 | セッションの境界は idle 2時間（0004 の「境界は日付のみ」を置き換え） |
| 0026 | 話し方は女性のやわらかい敬体に固定する（Hermes 既定の「俺」口調を上書き） |
| **0027** | **vault 全体を1リポジトリにし、`memex` は vault 全体を指す**（0008 を棄却） |
| **0028** | **書き込みは分離し、読み取りは統合する**（タグ語彙は vault 全体で共有） |
| **0029** | **ファイルを移動させず、リンクは vault root 起点のパスで書く**（0019 を置き換え） |
| **0030** | **同期は Obsidian Git の commit-and-sync に一本化**（0009 を置き換え） |
| **0031** | **llmwiki を同じ vault に置く**（wiki はテーマ単位、raw は共通） |
| **0032** | **vault の入口は `AGENTS.md`、`CLAUDE.md` は import 1行** |
| **0033** | **エージェントの手順は `.skills/` に置き、`.claude` / `.codex` から参照する** |
| **0034** | **`llmwiki/raw/` の整理を Hermes の仕事にするかは今は決めない**（検討結果は残してある） |
| **0035** | **コンテナに入るときは必ず Hermes の uid に降りる**（root で exec して vault を壊した） |
| **0036** | **`./data` の退避・復元は使い捨てコンテナの root で行う**（0035 の帰結。sudo を増やさない） |
| **0037** | **公開はサニタイズ済みスナップショットの別リポジトリで行う**（0003 の private 方針は維持） |

その他のドキュメント。

- `docs/setup.md` — セットアップ手順のチェックリスト
- `docs/hermes-notes.md` — 調べて分かった Hermes の仕様。判断ではなく事実の記録
- `docs/llm-wiki-pattern.md` / `docs/design-memo.md` — 外部由来の原典と設計時の会話メモ。
  **公開スナップショットには含めない**（ADR 0037）。ADR 中の参照はこの2つを指す
