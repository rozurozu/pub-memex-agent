# Hermes の仕様メモ

調べて分かったことを貯める。ADR ではない（判断ではなく事実の記録）。

## Discord の添付ファイル（2026-08-09 調査）

**読める。ただし信頼性について既知の報告がある。**

- アップロードは全てダウンロードされ、`~/.hermes/cache/documents/` にキャッシュされる
- **UTF-8 として読めるテキストは 100 KiB までプロンプトに自動注入される**（`.md` はここに該当）
- バイナリはパスだけが渡され、エージェントが `read_file` や `terminal` で自分で読む
- サイズ上限はデフォルト **32 MiB**。`DISCORD_MAX_ATTACHMENT_BYTES` 環境変数、または
  `discord.max_attachment_bytes` で変更可（`0` で無制限。ただしキャッシュ中は全部メモリに載る）
- Discord 側のアップロード上限はサーバーのブーストティア依存（無料枠 25 MB）。超過すると
  HTTP 413 になり、ローカルキャッシュパスへのリンクにフォールバックする

**既知の問題:** 「Discord の添付がエージェントのコンテキストに確実に渡らない」という issue
（NousResearch/hermes-agent#11860）が **"Closed as not planned"** かつ
`sweeper:implemented-on-main` ラベル付きでクローズされている。main では実装済みとも読めるが、
明確ではない。

**memex での扱い:** Discord への添付はあまり使わない想定。**Discord は思考の投げ捨て口であって、
資料の搬入口ではない**（ADR 0028）。外部から取り込む長文は MacBook から `llmwiki/raw/` に直接
置くので、Discord を経由する必要がそもそもない。**添付を設計の必須要素にはしない。**
動けば儲けもの、という位置づけ。

出典:
- https://hermes-agent.nousresearch.com/docs/user-guide/messaging/discord
- https://github.com/NousResearch/hermes-agent/issues/11860

## Discord の設定（公式ドキュメント / 2026-08-11 確認）

出典: https://hermes-agent.nousresearch.com/docs/user-guide/messaging/discord

- **招待スコープは `bot` + `applications.commands` の両方。** 後者が無いと
  `/sethome` `/model` `/reset` などが**候補にすら出ない**
- **Privileged Gateway Intents は2つとも必須**とドキュメントは書いている
  （Message Content / Server Members）。Message Content が無いと
  「イベントは届くが本文が空」になる
- 推奨の権限整数は `274878286912`。中身は View Channels / Send Messages /
  Send Messages in Threads / Read Message History / Add Reactions / Embed Links /
  Attach Files / Use External Emojis。**Create Public Threads は入っていない**
  （Discord の既定で `@everyone` に付いているため）
- **`DISCORD_AUTO_THREAD` の既定は `true`。発火条件は `@mention` されたときだけ。**
  原文は "every **@mention** in a regular text channel automatically creates a new thread"。
  `DISCORD_REQUIRE_MENTION=false` でも設定自体は生きており、mention 無しの投稿では
  スレッドは立たない。**リアクションだけではスレッドは立たない**
  （"Messages sent in existing threads or DMs are unaffected by this setting"）

  > ⚠️ **2026-08-11 訂正。** ここには以前「テキストチャンネルで反応するたびにスレッドが
  > 立つ」と書いてあったが**誤り**。この誤読を根拠に `DISCORD_AUTO_THREAD=false` に
  > していた。ADR 0025 で `true` に戻した。

- **ただし `discord.free_response_channels` / `no_thread_channels` に入れたチャンネルは
  auto-thread をバイパスして inline reply になる。** `DISCORD_REQUIRE_MENTION=false`
  （グローバル）が内部でこれと同じ扱いになるかは**ドキュメントに記載が無い＝未検証**。
  同じ扱いなら mention してもスレッドが立たない
- **エージェントが自分でスレッドを立てる手段はドキュメントに無い。** ゲートウェイ側の
  挙動なので、**ターンごとに「これはスレッドにする」と判断させることはできない**
- **エージェントが自分の居場所（スレッド / チャンネル / DM）を認識できるかは、
  ドキュメントに記述が無い＝未検証。** セッションが別々に張られることと、その事実が
  モデルのプロンプトに渡ることは別の話で、返信先の振り分けはゲートウェイ側の仕事
  （"Hermes replies in the same thread."）。`@mention` の文字列が本文に残るのか
  剥がされるのかも記載が無い。**居場所に依存する設計にしないこと**（ADR 0025）
- スレッド内は既定で mention 不要（`DISCORD_THREAD_REQUIRE_MENTION=false`）
- `DISCORD_HISTORY_BACKFILL` の既定は `true`、`..._LIMIT` は `50`。直近の
  スクロールバックがプロンプトに前置される。**memex では切っている**（ADR 0025）
- **DM は常に有効で、切る env はドキュメントに無い。** `DISCORD_ALLOWED_CHANNELS` の
  説明が "only responds in these channels (**plus DMs if allowed**)" なので、
  チャンネルのホワイトリストは DM に効かない可能性が高い。**未検証。**
  アクセス制御は `DISCORD_ALLOWED_USERS` / `DISCORD_ALLOWED_ROLES` に依存している

## セッションの境界（公式ドキュメント / 2026-08-11 確認）

出典: https://hermes-agent.nousresearch.com/docs/user-guide/sessions

**セッション鍵はチャットの種類ごとに決まる。** memex に関係するのは Discord の3つ。

| 種類 | 鍵 | 実質の粒度 |
|---|---|---|
| DM | `agent:main:discord:dm:<chat_id>` | **相手ごとに1本＝永久に1セッション** |
| チャンネル | `agent:main:discord:channel:<chat_id>:<user_id>` | チャンネル×人で1本 |
| スレッド | `agent:main:discord:group:<chat_id>:<thread_id>` | **スレッドごとに独立** |

**スレッド単位の分離は既定で成立している。** 設定は要らない。
（`thread_sessions_per_user` を立てればさらに人ごとに割れるが、利用者が1人なので無関係。）

**リセットは `~/.hermes/config.yaml` の `session_reset` セクション。env では設定できない。**

- `mode` は `none` / `idle` / `daily` / `both`。**既定は `none`＝自動リセットしない**
- `idle_minutes` の既定は **1440**（24時間）、`at_hour` の既定は **4**
- `idle` は「N 分無活動でセッションごとリセット」。**古いメッセージだけが落ちるのではない**
- **リセット直前にエージェントへ1ターン与えられる**
  （"Before a session is auto-reset, the agent is given a turn to save any important
  memories or skills"）。ADR 0004 の「出口は Hermes が自動で閉じる」はこれで実装できる
- platform ごとに変えたいときだけ `~/.hermes/gateway.json` の `reset_by_platform`。
  **memex は Discord しか使わないので要らない**

**⚠️ 既知の落とし穴:** *"Sessions with active background processes are never auto-reset,
regardless of policy."* バックグラウンドプロセスが残っていると**リセットが黙って走らない**。
`bg_process_max_age_hours`（既定 24）を過ぎたものは無視される（プロセスは kill されない）。
[Issue #29177](https://github.com/NousResearch/hermes-agent/issues/29177) は、これが原因で
idle/daily リセットが恒久的に止まる不具合として立っている。**リセットを前提に設計している
以上、動き出したら実際に切れているかを確認すること。**

**リセット後に backfill がどう動くかはドキュメントに記載が無い。** 直近50件を拾い直すなら、
エージェントは自分が既に `raw` へ追記した分を「新着」と誤認して二重に書く。安全側に倒して
`DISCORD_HISTORY_BACKFILL=false` にしてある（ADR 0025）。**これは推測に基づく予防措置。**

## `hermes cron` のスケジュール書式（2026-08-11 実測）

**`at 23:00` / `sun at 23:30` のような書式は存在しない。** 設定ファイルにこの形で書いていたが、
実機で `Invalid schedule` になった。受け付けるのは次の4種類だけ（エラーメッセージの原文）。

| | 例 | |
|---|---|---|
| Duration | `30m` / `2h` / `1d` | one-shot |
| Interval | `every 30m` / `every 2h` | recurring |
| **Cron** | `0 9 * * *` | cron expression |
| Timestamp | `2026-02-03T14:00:00` | one-shot at time |

**サブコマンドは揃っている。** `list` / `create`(add) / `edit` / `pause` / `resume` / `run` /
`remove`(rm, delete) / `status` / `tick`。以前「ジョブの削除 CLI を確認できていない」と
書いていたのは誤りだった。

- **`run`** は「次のスケジューラのティックで1回走らせる」。**登録直後の疎通確認に使える**
- **`tick`** は due なジョブを1回実行して終了する
- `--accept-hooks` で未確認のシェルフックを TTY プロンプト無しに自動承認できる
  （`HERMES_ACCEPT_HOOKS=1` と同等）

## `HERMES_WRITE_SAFE_ROOT` はイメージに焼かれている（2026-08-11 調査）

**名前は「安全な root」と読めるが、意味は「書き込みが許される可変領域の宣言」で、ここ以外への
書き込みは一律 deny される。** イメージは `ENV HERMES_HOME=/opt/data` の直後に同じ値で
`ENV HERMES_WRITE_SAFE_ROOT=/opt/data` を置き、同じかたまりに `HERMES_DISABLE_LAZY_INSTALLS=1` /
`PYTHONDONTWRITEBYTECODE=1` がある。固定しているテストの名前が
`test_hermes_user_cannot_modify_install_but_can_write_data`。**守っている対象は `/opt/hermes`
（イミュータブルなアプリ本体）と OS** であって、データの置き場を決める設定ではない。
memex での対処は ADR 0024。

- 判定は `agent/file_safety.py` の `is_write_denied()`。**承認プロンプトは無い。** 公式ドキュメントは
  "paths outside require approval" と書いているが、実装はハードエラーを返すだけ
- 区切りは `os.pathsep`（Unix なら `:`）。空文字にすると判定ごとスキップされる（`.env` や
  `/etc/shadow` の絶対 denylist は別判定なので残る）
- 読み取りは完全に別判定（`get_read_block_error`）。safe root と無関係に、`.env` / `.envrc` 等の
  名前のファイルは**ディスク上どこにあっても読めない**

**効くのは `tools/file_operations.py` の4つだけ。**

| ツール | 効く | 備考 |
|---|---|---|
| `write_file` / `patch` / `delete_path` | ✅ | |
| `move_file` | ✅ | src と dst の両方を見る |
| terminal | ❌ | `tools/file_tools.py` は読み取り側の判定しか import していない |
| memory ツール | ❌ | file_safety を import しない |
| `skill_manage` | ❌ | 自前の atomic write |
| Hermes 内部（`/model` → config.yaml、`/sethome` → .env、SQLite、cron） | ❌ | Python 直書き |

つまり**「git は通るのにノートが書けない」という壊れ方をする**（`/opt/bin/*.sh` は terminal 経由
なので無傷）。しかもエラー文言はただの `.md` でも
`Write denied: '...' is a protected system/credential file.`。credential file ではないので、
この文言に引きずられて `.env` 周りを調べにいかないこと。

## イメージの中身（`nousresearch/hermes-agent:latest` / 2026-08-09 実測）

arm64 を pull して確認した。圧縮後 0.90 GB。

| | |
|---|---|
| OS | Debian GNU/Linux 13 (trixie) |
| git | **2.47.3** |
| ssh | **OpenSSH 10.0p2** |
| curl / sed / awk / timeout | あり |
| jq | **無い** |
| `/bin/sh` | dash（bash も `/usr/bin/bash` にある） |
| 起動時のユーザー | uid=0。s6 が起動後に専用 uid へ降格する |

**memex の設計にとって重要なのは git があること**（`scripts/agent/` が git 前提）。
ssh もあるので deploy key も技術的には使えるが、採らなかった理由は ADR 0021。

**スクリプトを書くときは `jq` を当てにしないこと。** `/bin/sh` は dash なので bash 依存の
構文（`[[ ]]`、配列）も使えない。`scripts/agent/*.sh` は POSIX sh で書いてある。

## `docker exec` は s6 の降格を引き継がない（2026-08-11 実測）

**`docker exec memex id` は `uid=0(root)` を返す。これは Hermes 本体の uid ではない。**
イメージの `USER` は root のままで、s6 が降格させるのは**起動時の本体プロセスだけ**。
後から exec する側はその外にいる。

- Hermes 本体の uid は `./data` の所有者を見れば分かる（s6 が `uid 10000・700` に変える）
- 降りるには `docker exec -u 10000:10000 memex ...`。プロセス側から見るなら
  `docker exec memex ps -eo user,uid,args`
- **root のまま `hermes` や `git` を動かすと、作られたファイルが root 所有になり、
  本体の Hermes が書けなくなる。** 実際に vault の `thoughts/` がこれで壊れた

`-u` を付けない疎通確認は root の万能権限で素通りするので、**検査として成立しない。**
memex の対処は ADR 0035（Makefile とスクリプトの exec に `-u` を既定で付け、
`make vault-check` で uid を落として書き込みを試す）。

## macOS の Docker bind mount 越しでは git の rebase / checkout が誤爆する（2026-08-09 実測）

**開発マシン（macOS + Docker Desktop）で `scripts/agent/` を試験したときの実測。**

作業ツリーが確実にクリーンな状態（直前に commit 済み）でも、bind mount したリポジトリで
`git pull --rebase` すると次で落ちる。

```
error: Your local changes to the following files would be overwritten by merge: HOME.md
```

`git status` は clean と言う。`status` は stat が食い違ったら中身を再ハッシュして判定するが、
`checkout` 側（`unpack_trees` の up-to-date 判定）は **stat の比較だけで打ち切る**ため、
FUSE 越しに stat がぶれると「ローカルに変更あり」と誤判定する。

- **コンテナ内のファイルシステムに置けば起きない**（同じスクリプト・同じ手順で成功する）
- **Linux の bind mount では起きないはず**（stat が正確・inode も保存される）。ただし
  **本番の Mac mini(Linux) では未検証**
- 同じディレクトリを**2箇所にマウントすると悪化する**（inode がマウントごとに変わる）

**開発マシンで「動かない」ように見えても、それが本番の挙動とは限らない。** 検証は
コンテナ内 FS で行うこと。本番投入後、最初の 27:00 の push が通るかを必ず確認する。
