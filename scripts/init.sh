#!/usr/bin/env bash
# ============================================================================
# init.sh — host.env を読んで、バックアップ先を用意し、./data へ種をコピーする。
#
# **host.env は先に手で作っておくこと。**
#     cp host.env.example host.env
#     $EDITOR host.env
#
# ここで雛形を作らないのは、作った直後に雛形のままの BACKUP_DIR（/mnt/hdd/...）を
# mkdir しようとして permission denied で落ちるため。作る側と使う側を分けてある。
# ============================================================================
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ ! -f host.env ]]; then
  echo "ERROR: host.env が無い。先に作って編集すること:" >&2
  echo "         cp host.env.example host.env" >&2
  echo "         \$EDITOR host.env      # VAULT_DIR / VAULT_REMOTE / BACKUP_DIR" >&2
  exit 1
fi

# --- host.env の健全性チェック ---------------------------------------------
# host.env は shell で読む（`. ./host.env`）。値に < や > があるとリダイレクトとして
# 解釈され、**エラーを出しながら終了コード 0 を返し、値が黙って切り詰められる。**
# 雛形の山括弧を消し忘れたまま進むのが一番危ないので、ここで止める。
# 見るのは KEY=VALUE の行だけ。コメント行の説明文にも < > は出てくる。
bad_lines="$(grep -nE '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=.*[<>]' host.env || true)"
if [[ -n "$bad_lines" ]]; then
  echo "ERROR: host.env の値に < または > が入っている。" >&2
  echo "$bad_lines" >&2
  echo "       host.env は shell で読むため、< > はリダイレクトとして解釈され、" >&2
  echo "       値が黙って切り詰められる。山括弧を外して実値にすること。" >&2
  exit 1
fi

# shellcheck source=/dev/null
. ./host.env

: "${VAULT_DIR:?host.env の VAULT_DIR が未設定}"
: "${VAULT_REMOTE:?host.env の VAULT_REMOTE が未設定}"
: "${BACKUP_DIR:?host.env の BACKUP_DIR が未設定}"

if [[ "$VAULT_REMOTE" == *YOUR_ACCOUNT* ]]; then
  echo "ERROR: host.env の VAULT_REMOTE が雛形のまま（YOUR_ACCOUNT）。実値にすること。" >&2
  exit 1
fi

# --- バックアップ先を用意する（作れなくても致命ではない）--------------------
if [[ -d "$BACKUP_DIR" ]]; then
  echo "skip  : $BACKUP_DIR は既存"
elif mkdir -p "$BACKUP_DIR" 2>/dev/null; then
  echo "ensure: $BACKUP_DIR"
else
  echo "WARN  : $BACKUP_DIR を作れなかった（権限不足）。" >&2
  echo "        root が要る場所なら、先に手で作って自分の所有にすること:" >&2
  echo "          sudo mkdir -p '$BACKUP_DIR' && sudo chown -R \"\$USER:\$USER\" '$BACKUP_DIR'" >&2
  echo "        バックアップを後回しにするなら host.env の BACKUP_DIR を ./backups にしてよい。" >&2
fi

# --- 種を ./data へ ---------------------------------------------------------
scripts/seed.sh
