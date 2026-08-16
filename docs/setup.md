# セットアップ手順

**やることを全部並べたチェックリスト。** 上から順に実行する。

登場するマシンは2台。混同しないこと。

- **Mac mini** — Hermes（Docker）が動く。Linux
- **MacBook** — Obsidian で vault を読む

---

## 0. 先に用意しておくもの（どのマシンでもよい）

- [ ] **Sakana のアカウントと API キー**（Fugu を使う。`OPENAI_API_KEY` に入れる値）
- [ ] **GitHub のリポジトリ2つ**。どちらも **private**
  - `memex` — vault（思考データ）
  - `memex-agent` — この設定リポジトリ。**public にしてはいけない**（ADR 0003）
- [ ] **fine-grained PAT**（ADR 0021）
  - Repository access → Only select repositories → **`memex` だけ**
  - Repository permissions → **Contents: Read and write**（Metadata: Read は自動）
  - Expiration → **No expiration**
  - ⚠️ classic PAT は使わない
- [ ] **Discord のサーバー**（自分専用でよい）と、投稿用のチャンネル1つ

---

## 1. Mac mini — OS とミドルウェア

- [ ] **Linux を入れる**（Debian 12 / 13 想定。`scripts/firewall.sh` が iptables 前提）
  - 2011 Mac mini なので **amd64（x64）**
- [ ] **タイムゾーンを JST にする**

  ```sh
  sudo timedatectl set-timezone Asia/Tokyo
  sudo timedatectl set-ntp true
  timedatectl        # Time zone: Asia/Tokyo, NTP: active を確認
  ```

  > **1日の区切りが 27:00**（ADR 0013）なので、**ホストの時刻がずれると設計ごとずれる。**
  > コンテナ側の `TZ` は compose で固定してあるが、systemd timer はホストの時刻で動く。

- [ ] **Docker Engine + compose plugin** を入れる
- [ ] **自分を docker グループに入れる**（入れたら再ログイン）

  ```sh
  sudo usermod -aG docker "$USER"
  ```

- [ ] `git` / `make` / `curl` / `tar` が入っていること
- [ ] **メモリを確認する。** nerdhealth-agent(2g) と同居するなら合計 3.5g を使う。
  足りなければ `compose.yml` の `mem_limit` を下げる

---

## 2. Mac mini — memex-agent を構築

### 2-1. clone する

```sh
sudo mkdir -p /opt/memex-agent
sudo chown "$USER:$USER" /opt/memex-agent      # ★ 自分の所有にする
git clone <memex-agent の URL> /opt/memex-agent
cd /opt/memex-agent
```

> **なぜ chown が要るか:** `/opt` は root の所有なので、`sudo` 無しでは中に作れない。
> `sudo mkdir` で作ると root 所有のままになり、以後 `make` が `./data` や `host.env` を
> 作れない。**所有者さえ自分なら動く**ので `sudo chown "$USER"`（グループは root のまま）
> でも支障はないが、揃えておくほうが分かりやすい。

### 2-2. `host.env` を作って編集する

**`make init` より先。** コピーするだけ。

```sh
cp host.env.example host.env
$EDITOR host.env
```

- [ ] **`host.env` を編集**

  ```
  VAULT_DIR=/opt/memex
  VAULT_REMOTE=https://github.com/自分のアカウント/memex.git
  DASHBOARD_PORT=8644
  BACKUP_DIR=/mnt/hdd/memex-agent/backups
  BACKUP_MOUNT=/mnt/hdd
  KEEP=30
  ```

  > **`VAULT_DIR` の名前と場所は自由に変えてよい。** Hermes が見るのは常にコンテナ内の
  > `/opt/memex` で、**ホスト側の名前はどこにも波及しない**（`compose.yml` のマウントの
  > 左辺と `vault-init.sh` にしか出てこない）。既定を `/opt/memex` にしてあるのは、
  > 設定リポジトリ `/opt/memex-agent` と並び、GitHub のリポジトリ名ともコンテナ内の
  > パスとも一致して、読むときに迷わないから。

  > **`DASHBOARD_PORT` は既に塞がっていたら空き番号に変える。** `make up` が
  > `port is already allocated` で落ちるのはこれ。**コンテナ内の listen は 8642 固定**
  > なので、変えてよいのはホスト側だけ。誰が使っているかは `sudo ss -tlnp | grep 8644`。
  > 既定を 8644 にしてあるのは、8642 を nerdhealth-agent が使い、8643 も塞がっていたから。

  > ⚠️ **値に `< >` を書かないこと。** `host.env` は shell で読むので、`< >` は
  > リダイレクトとして解釈され、**エラーを出しながら終了コード 0 を返し、値が黙って
  > 切り詰められる。** `make init` が検査して止めるようにしてある。
  >
  > ⚠️ **`VAULT_REMOTE` は HTTPS で書く。** ssh URL にしない（ADR 0021）。
  >
  > **`BACKUP_DIR` に外付け HDD 等を指すなら、先にマウントして自分の所有にしておく。**
  > 作れなければ警告が出るだけで先へは進むが、`make backup` は失敗する。
  > バックアップを後回しにするなら `BACKUP_DIR=./backups` / `BACKUP_MOUNT=`（空）でよい。
  >
  > ```sh
  > sudo mkdir -p /mnt/hdd/memex-agent/backups
  > sudo chown -R "$USER:$USER" /mnt/hdd/memex-agent
  > ```

### 2-3. `make init` — 種を入れる

```sh
make init
# ensure: /mnt/hdd/memex-agent/backups
# seeded: prompts/SOUL.md -> data/SOUL.md
# seeded: config/config.yaml -> data/config.yaml
# seeded: .env.example -> data/.env
```

- [ ] **`data/.env` を編集**（`.env.example` に各項目の説明がある）

  | 変数 | 値 |
  |---|---|
  | `OPENAI_API_KEY` | Sakana の API キー |
  | `GITHUB_TOKEN` | 上で作った fine-grained PAT |
  | `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD` | 長いランダム文字列 |
  | `DISCORD_BOT_TOKEN` | 手順3で取る |
  | `DISCORD_ALLOWED_USERS` | 手順3で取る |
  | `DISCORD_ALLOWED_CHANNELS` | 手順3で取る |

- [ ] **vault を clone して起動する**（`vault-init` は**2回**実行する）

  ```sh
  make vault-init      # 1回目: clone する（この時点ではホスト所有）
  make up              # 起動
  make vault-init      # 2回目: 所有者を合わせ、書けるかまで確認する ★必須
  make sync-check      # コンテナから git が通るか確認
  ```

  > 2回目を忘れると **Hermes が vault に書けない。** 起動時に s6 が `./data` を
  > 専用 uid（既定 10000）所有にするので、その値を読み取って vault に写している。
  > 2回目は最後に **`uid=10000` に降りて実際に touch し、書けることを確かめる**
  > （ADR 0035）。`ok    : 書ける` が出れば通っている。
  >
  > ⚠️ **`GITHUB_TOKEN` を先に書いておくこと。** `memex` は private なので、
  > **初回の clone にも PAT が要る。** `DISCORD_*` はまだ空でよい。

---

## 3. Discord

### 3-1. Bot を作る

- [ ] https://discord.com/developers/applications → **New Application**
- [ ] **Bot** タブ → **Privileged Gateway Intents** を **2つとも ON**
  - **MESSAGE CONTENT INTENT** — 必須。OFF だと**イベントは届くが本文が空**になる
  - **SERVER MEMBERS INTENT** — Hermes の公式ドキュメントは必須としている
    （ユーザー名の解決に使う）。nerdhealth-agent の README は「通常は不要」と
    書いているが、**ドキュメントに従って ON にしておく**ほうが詰まらない
- [ ] **Reset Token** → トークンをコピー → `data/.env` の `DISCORD_BOT_TOKEN` へ
  （**1度しか表示されない**）

### 3-2. サーバーに招待する

- [ ] **OAuth2 → URL Generator**

  **Scopes は2つとも選ぶ。**

  | | |
  |---|---|
  | `bot` | Bot として参加する |
  | **`applications.commands`** | **これが無いと `/sethome` が候補にすら出ない** |

  **Bot Permissions**（Hermes の推奨セット = 権限整数 `274878286912`）。

  - View Channels
  - Send Messages
  - **Send Messages in Threads** ← 対話モードで使う
  - Read Message History
  - **Add Reactions** ← 普段はリアクションだけ返す（ADR 0004）
  - Embed Links / Attach Files / Use External Emojis

  > **Create Public Threads は入っていない。** Discord の既定で `@everyone` に
  > 付いているので、スレッドを立てるのが**人間なら Bot 側には要らない**。
  > 立たないときだけ足す。

- [ ] 生成された URL を開いて、自分のサーバーに追加

> **スコープを後から足したら `make restart`。** スラッシュコマンドは起動時に
> 登録されるので、再起動しないと `/sethome` が出てこない。

### 3-3. ID を控える

- [ ] Discord の **設定 → 詳細設定 → 開発者モード を ON**
- [ ] 自分を右クリック → **ユーザーIDをコピー** → `DISCORD_ALLOWED_USERS`
- [ ] 使うチャンネルを右クリック → **チャンネルIDをコピー** → `DISCORD_ALLOWED_CHANNELS`

> `DISCORD_ALLOWED_USERS` が空だと**全ユーザーが拒否される**（安全側の既定）。
> `DISCORD_REQUIRE_MENTION=false` にしてあるので、**チャンネルの制限は実質必須**。

- [ ] **`DISCORD_AUTO_THREAD=true` / `DISCORD_HISTORY_BACKFILL=false` を確認する**
  （どちらも `.env.example` の既定。ADR 0025）

  > **auto thread は @mention のときだけ発火する。** 普通に投げればスレッドは立たない
  > ので、投げ捨てがスレッドで埋もれることはない。
  > **@mention 自体は対話モードの宣言ではない**（宣言は「対話モードにして」と言葉で行う）。
  > エージェントは自分でスレッドを立てられないので、対話に入るときに mention しておくと
  > 往復がスレッドに収まる、というだけ。
  >
  > **対話モードは明示的な宣言だけで始まる**（ADR 0004 / 0025）。スレッドを開いただけでは
  > 始まらない。エージェントが自分の居場所（スレッドかチャンネルか）を認識できるかは
  > **ドキュメントに記述が無く未検証**なので、居場所に依存しない設計にしてある。
  >
  > **backfill は切る。** 既定は直近50件をプロンプトに前置するが、セッションが切れた直後に
  > これが走ると、エージェントが**同じ投稿を `raw` に二重に追記しうる**。

### 3-4. 反映して繋ぐ

```sh
make restart          # data/.env はプロセス起動時に読まれる
make logs             # 繋がったか確認
```

> **`hermes setup`（対話ウィザード）は走らせない**（ADR 0023）。ウィザードが書くのは
> `.env` と `config.yaml` の2つだけで、**どちらも `make init` が種から置いてある**。
> 走らせると `providers.sakana` の設定を丸ごと差し替えられる恐れがある。
> `Makefile` に `setup` ターゲットを置いていないのはそのため。

- [ ] Discord のチャンネルで **`/sethome`** を打つ（通知の宛先が決まる）
- [ ] 何か1行投げて、リアクションが返ることを確認する

---

## 4. cron を登録する（**これが1日のリズムそのもの**）

- [ ] **4本まとめて登録する**

  ```sh
  make cron-install     # プロンプトの正本は config/cron/*.txt
  make cron-list        # 登録されたか確認（ID もここで見る）
  ```

| 時刻 | 内容 |
|---|---|
| `0 23 * * *` | 振り分けてファイルに書き、報告する |
| `0 3 * * *`（＝27:00） | 締め → HOME.md 再生成 → コミット → push |
| `0 8 * * *` | HOME.md 全文 + 変更点を送る |
| `30 23 * * 0` | 壊れリンク検査 / 対話モードのリマインド / ピンの棚卸し |

> ⚠️ **コンテナに入って `hermes cron create` を手で叩かないこと。** 長い日本語プロンプトを
> `sh` に貼ると、継続行と全角文字が混ざって入力が壊れる。**Hermes に登録させるのも避ける**
> （リポジトリの文言と実際に登録される内容がずれる）。理由は `config/cron/jobs.md`。

- [ ] **★ 夜まで待たずに1本走らせて、パスが正しいか確かめる**

  ```sh
  make vault-check                              # 先に権限を見る（下記）
  make hermes ARGS="cron run <23:00 のジョブ ID>"
  ```

  > 23:00 / 03:00 を待つと、パスの間違いが夜中まで見つからない。`cron run` は次の
  > スケジューラのティックで1回だけ実行する。
  >
  > ⚠️ **`docker exec` を直接叩いてジョブを走らせないこと。** `docker exec` は既定で
  > **root** で入る（s6 が降格させるのは起動時の本体プロセスだけ）。root で 23:00 の
  > ジョブを走らせると、**そのとき作られた `thoughts/` 配下が root 所有になり、以後
  > 本体の Hermes が書けなくなる。** 実際にこれで壊した（ADR 0035）。`make` の各
  > ターゲットは `-u` を付けて Hermes の uid に降りるので、必ず `make` 経由で叩く。

- [ ] **`make sync-now` を1回叩いて、実際に push が通ることを確認する**
  （⚠️ 未コミットの変更があれば本当に commit & push される）

  > vault を触るコマンドは4つある。**GitHub に反映するのは `sync-now` だけ。**
  >
  > | | |
  > |---|---|
  > | `make vault-check` | Hermes の uid で書けるか試す（touch してすぐ消す） |
  > | `make sync-check` | 状態を見る。読むだけ |
  > | `make sync-pull` | GitHub から取り込むだけ |
  > | `make sync-now` | 27:00 と同じ処理を今すぐ1回（commit → pull → push） |

---

## 5. バックアップと安全境界

- [ ] **夜間バックアップ**（毎日 04:30）

  ```sh
  make backup           # まず手動で1回通す
  make backup-timer     # systemd user timer を導入
  sudo loginctl enable-linger "$USER"    # ★未ログインでも動かすのに1回だけ必要
  systemctl --user list-timers | grep memex-backup
  ```

  > 対象は `./data` だけ。**vault はバックアップしない**（GitHub が正本）。
  >
  > ⚠️ **tar は使い捨てコンテナ（`alpine:3`）の中で走る**（ADR 0036）。`./data` は Hermes の
  > uid・700 なのでホストユーザーからは読めない。**初回は alpine を pull する**ので、
  > `make backup` を1回手で通しておくこと。`sudo` は要らない（docker グループだけで完結する）。
  > 失敗しても Hermes は必ず再開される。

- [ ] **egress 牢**

  ```sh
  make subnet                                   # 例: 172.19.0.0/16
  sudo make firewall SUBNET=172.19.0.0/16
  ```

  > nerdhealth-agent と同居するなら、**両方のネットワークにそれぞれ適用する**。
  > Debian では `iptables-persistent` などで永続化しないと再起動で消える。

---

## 6. self-hosted runner（CI/CD を使うなら・任意）

**`nerdhealth-agent` の runner は使い回せない。** 個人アカウントの self-hosted runner は
**リポジトリ単位**なので、`memex-agent` 用にもう1台登録する。同じ Mac mini に同居できる。

### 6-1. 登録

- [ ] GitHub の `memex-agent` → **Settings → Actions → Runners → New self-hosted runner**
  → **Linux / x64** を選ぶ
- [ ] 表示されるコマンドをそのまま実行する。**ディレクトリは nerdhealth のと分ける**

  ```sh
  mkdir -p ~/memex-agent-runner && cd ~/memex-agent-runner
  # ↓ バージョンと token はページに表示されたものを使う（token は約1時間で失効）
  curl -o actions-runner-linux-x64.tar.gz -L https://github.com/actions/runner/releases/download/v<ver>/actions-runner-linux-x64-<ver>.tar.gz
  tar xzf actions-runner-linux-x64.tar.gz
  ./config.sh --url https://github.com/<自分>/memex-agent --token <TOKEN>
  ```

  `config.sh` の質問はすべて既定（Enter）でよい。ラベルは既定で
  `self-hosted, Linux, X64` が付き、ワークフローの `runs-on: [self-hosted]` に当たる。

### 6-2. サービスとして登録する（`run.sh` は前景実行）

`./run.sh` はターミナルを閉じると止まる。**動作確認用。** 常駐させるには
`config.sh` が生成した `svc.sh` を使う。

```sh
cd ~/memex-agent-runner
sudo ./svc.sh install         # systemd の unit を作って enable する
sudo ./svc.sh start
sudo ./svc.sh status
```

- [ ] 確認

  ```sh
  systemctl list-units --type=service | grep actions.runner
  # actions.runner.<自分>-memex-agent.<ホスト名>.service
  ```

  > これは **system サービス**（`systemctl --user` ではない）。
  > バックアップ timer と違って **linger は不要**。
  > unit ファイルは `/etc/systemd/system/` にできる。

### 6-3. runner に必要な権限

- [ ] **runner を動かすユーザーを docker グループに入れる**
  （`validate` ジョブが shellcheck / yq を `docker run` する）
- [ ] **`make reseed` が `sudo cp` / `sudo chown` を使う**ので、NOPASSWD sudo が要る

  ```
  # visudo で追記（<user> は runner のユーザー）
  <user> ALL=(root) NOPASSWD: /bin/cp, /bin/chown, /bin/chmod
  ```

  > ⚠️ **docker グループに入れた時点で実質 root 相当**（docker socket 経由で何でもできる）
  > なので、ここの粒度を厳密に絞っても実質的な意味は薄い。手間とのバランスで決めてよい。

- [ ] 稼働ディレクトリが `/opt/memex-agent` 以外なら、
  リポジトリ変数 **`DEPLOY_DIR`** を設定する（Settings → Secrets and variables → Actions → Variables）

### 6-4. CI が何をするか / しないか

| | |
|---|---|
| **する** | `main` への push で `prompts/` `config/` `scripts/` が変わったら、稼働ディレクトリを `origin/main` に同期して `make reseed`（＝再起動）し、起動を確認する |
| **しない** | **初回構築。** `data/` と `host.env` は git に入っていないので、手順2は手でやる |

`scripts/agent/` は `:ro` マウントなので、`git reset --hard` で更新された時点で
**再起動なしに反映される**（ADR 0022）。再起動が要るのは `SOUL.md` と `config.yaml`。

---

## 7. MacBook 側（Mac mini ではない）

- [ ] **Obsidian を入れる**
- [ ] **`memex` を clone し、そのフォルダ自体を「保管庫として開く」**（例: `~/Documents/memex`）

  ```
  ~/Documents/memex/   ← clone したもの。ここを保管庫として開く
  ├── thoughts/        ← Hermes が書く
  └── llmwiki/         ← MacBook のエージェントが書く
  ```

  > **vault 全体が1リポジトリ**（ADR 0027）。親フォルダを作ってその下に並べる必要はない。
  > 置き場所は自由。

- [ ] **Obsidian の設定 → ファイルとリンク → 新規リンクの形式 → 「vault 内の絶対パス」**
  （Absolute path in vault）

  > ⚠️ **これを設定しないとリンクが混ざる。** vault root 起点のパスで書く前提で設計している
  > （ADR 0029）。`thoughts/` と `llmwiki/` に同名のファイルがありうるので、
  > 「可能なら最短の形式」だと曖昧になる。**ファイルはどこにも移動しない設計なので、
  > パスを書いても壊れない。**

- [ ] **`thoughts/HOME.md` は編集しない。** 毎日まるごと再生成されるので消える（ADR 0012）。
  禁止ではなく事実の説明
- [ ] **Obsidian Git を入れる**（ADR 0030）。**先に `Split automatic commit and push` を ON**
  にすること。これで設定項目の名前が変わるので、そのうえで:

  | 設定 | 値 |
  |---|---|
  | `Auto commit interval` | `15` |
  | `Auto commit after stopping file edits` | ON |
  | `Auto push interval` | `15` |
  | `Auto pull interval` | `15` |

  > ⚠️ **編集停止条件が効くのは commit だけ。** push と pull は素直に15分ごとに走る
  > （編集中でも pull が来る）。ingest の途中でコミットされないという要件は commit 側の
  > 条件だけで守られるので、これで足りる。
  >
  > **gitignore するのは `.obsidian/workspace.json` と `.obsidian/workspace-mobile.json`
  > だけ**（開くたびに変わるワークスペース状態。`.gitignore` に入れてある）。
  > `.obsidian/` を丸ごと外すと、追跡を切った時点で**他のクローンでは削除として届き**、
  > Obsidian Git 本体が消える。

- [ ] **エージェントは vault ルートで起動する。** `AGENTS.md` も `.skills/` も
  プロジェクトルート基準で探されるので、`llmwiki/` の中で起動すると**どちらも読まれない**
  （ADR 0032 / 0033）

---

## まだ作っていないもの

- ~~MacBook 側の定期 `git pull`（launchd）~~ → **廃案。** Obsidian Git を使うので plist は不要
  になった（ADR 0030）
- **llmwiki の最初のテーマ。** vault で `llmwiki-theme` skill を呼ぶ（ADR 0033）。
  使い始めるまで空でよい

---

## 動き出したかの確認

| いつ | 見るもの |
|---|---|
| すぐ | **`make vault-check` が全部 `ok`**（← ここが NG なら 23:00 も 27:00 も動かない） |
| すぐ | Discord に何か投げて**リアクションが返る**（応答は返らない） |
| すぐ | **`@mention` を付けて投げるとスレッドが立つ**（← 未検証。下記） |
| 2時間後 | **セッションが切れている**（← 未検証。下記） |
| その日の 23:00 | 「これはこっち、これはそっちにしました」が届く |
| 翌 03:00 | GitHub の `memex` に**コミットが1つ増えている**（← 最重要。ここが通れば同期は生きている） |
| 翌 08:00 | HOME.md 全文と変更点が届く |

**ADR 0025 は未検証の前提を2つ抱えている。動き出したら必ず確かめること。**

- **`@mention` でスレッドが立つか。** ドキュメントは `free_response_channels` が auto-thread を
  バイパスすると書いており、`DISCORD_REQUIRE_MENTION=false` が内部で同じ扱いなら立たない。
  立たなければ**人間が手でスレッドを作れば同じこと**なので運用は壊れない。SOUL.md も
  「本人が手で立てたスレッドでも同じ」と書いてある
- **2時間の idle reset が実際に走るか。** *"Sessions with active background processes are
  never auto-reset"* という仕様があり、[Issue #29177](https://github.com/NousResearch/hermes-agent/issues/29177)
  では滞留したバックグラウンドプロセスがリセットを恒久的に止める不具合が報告されている。
  2時間空けてから投げ、**前の話題を覚えていないこと**で確認する

**最初の 27:00 の push が通るかを必ず確認すること。** macOS の Docker では bind mount 越しに
git が誤爆する既知の挙動がある（`docs/hermes-notes.md`）。Linux では起きないはずだが、
**本番では未検証**。

**書けなくなったときは、まず所有者を疑う。** 症状は「Discord には反応するのにノートが残らない」
「23:00 の報告が来ない」「27:00 のコミットが増えない」。

```sh
make vault-check      # NG が出た行の所有者を見る
make vault-init       # 直す（sudo chown -R <Hermes の uid> して、書けるか検証まで行う）
```

`docker exec` で入って直そうとしないこと。**root で入るので、直すつもりの操作が新しい
root 所有ファイルを増やす**（ADR 0035）。
