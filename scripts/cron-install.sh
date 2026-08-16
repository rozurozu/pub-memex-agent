#!/usr/bin/env bash
# ============================================================================
# cron-install.sh — 1日のリズム（cron 4本）を稼働中の Hermes に登録する。
#
#   使い方:   make cron-install
#
# プロンプトの正本は config/cron/*.txt。このスクリプトは時刻と対応付けて流すだけで、
# 文言を二重に持たない。変えるときは .txt を直し、ジョブを消してから再実行する。
#
# **手でコンテナに入って貼り付けないこと。** 長い日本語プロンプトを sh に貼ると、
# 継続行と全角文字が混ざって入力が壊れる（実際に踏んだ）。
#
# ⚠ スケジュールは **cron 式**で書く。`at 23:00` のような書式は受け付けない
#   （docs/hermes-notes.md）。コンテナの TZ は Asia/Tokyo（compose.yml）なので、
#   ここに書く時刻は JST。ずれると 27:00 の区切り（ADR 0013）ごと壊れる。
# ============================================================================
set -euo pipefail

cd "$(dirname "$0")/.."

[[ -f host.env ]] || { echo "ERROR: host.env が無い。make init を先に実行すること。" >&2; exit 1; }

COMPOSE=(docker compose --env-file host.env)
SERVICE=memex-agent

# --- 降格先の uid を決める（ADR 0035）---------------------------------------
# ⚠ `docker exec` は既定で **root** で入る。s6 が降格させるのは起動時の本体プロセスだけで、
#   後から exec する側は引き継がない。root のまま hermes を動かすと、cron ジョブが作った
#   ノートも SQLite も root 所有になり、**本体の Hermes が二度と書けなくなる。**
#   ./data の所有者が Hermes の uid なので、そこへ降りて実行する。
[[ -e data ]] || { echo "ERROR: data/ が無い。make init → make up を先に実行すること。" >&2; exit 1; }
uid="$(stat -c '%u' data 2>/dev/null || stat -f '%u' data)"
gid="$(stat -c '%g' data 2>/dev/null || stat -f '%g' data)"
if [[ -z "$uid" || "$uid" == "0" ]]; then
  echo "ERROR: data/ の所有者が Hermes の uid になっていない（uid=${uid:-不明}）。" >&2
  echo "       make up の後、s6 が降格を終えてから実行すること。" >&2
  exit 1
fi

# -T: TTY を割り当てない。付けないと引数に載せた改行や全角が化ける。
hermes_cron() { "${COMPOSE[@]}" exec -u "$uid:$gid" -T "$SERVICE" hermes cron "$@"; }

# --- 二重登録の防止 ---------------------------------------------------------
# 同じジョブを2回入れると通知が2倍来る。既存があれば止めて、消し方を案内する。
# ⚠ このスクリプトは常に4本まとめて登録する。1本だけ入れ直すことはできないので、
#   ジョブが1本でも残っていれば中止する（1本消しただけでは通らない）。
existing="$(hermes_cron list 2>&1 || true)"
if ! grep -q "No scheduled jobs" <<<"$existing"; then
  echo "ERROR: 既にジョブが登録されている。二重登録を避けるため中止した。" >&2
  echo >&2
  echo "$existing" >&2
  echo >&2
  echo "このスクリプトは4本まとめて登録する。**全部消してから**再実行すること:" >&2
  echo "  make hermes ARGS=\"cron rm <ID>\"      # 上の ID を1つずつ" >&2
  echo >&2
  echo "1本だけ直したいなら、消さずに編集する:" >&2
  echo "  make hermes ARGS=\"cron edit <ID>\"" >&2
  exit 1
fi

# --- 登録 -------------------------------------------------------------------
install_job() {  # schedule prompt_file label
  local schedule="$1" file="$2" label="$3"
  [[ -f "$file" ]] || { echo "ERROR: $file が無い" >&2; exit 1; }
  echo "create: ${label}  (${schedule})"
  hermes_cron create "$schedule" "$(cat "$file")" --deliver discord
}

echo "cron を4本登録する（コンテナ TZ = Asia/Tokyo）"
echo

install_job "0 23 * * *"  config/cron/2300-sort.txt   "23:00 振り分けて報告"
install_job "0 3 * * *"   config/cron/0300-close.txt  "03:00 締め・コミット・push"
install_job "0 8 * * *"   config/cron/0800-notify.txt "08:00 HOME.md と変更点"
install_job "30 23 * * 0" config/cron/weekly.txt      "日曜 23:30 週次"

echo
echo "登録済み一覧:"
hermes_cron list
echo
echo "★ 夜まで待たずに1本試すこと:  make hermes ARGS=\"cron run <ID>\""
