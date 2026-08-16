#!/usr/bin/env bash
# ============================================================================
# backup.sh — /opt/data(= ./data) を安全に退避する。
#
# 価値が貯まるのは ./data（SQLite + 育った記憶 + 鍵 + cron）。失うと全履歴が消える。
# 稼働中に丸ごと tar すると SQLite の書き込み途中を掴む恐れがあるため、
# コンテナを一時停止 → tar → 再開 する（数秒のダウンタイムで整合性を確保）。
#
# ★ vault は対象外。GitHub が正本で、毎日 push している（ADR 0021）。ローカルの作業コピーが
#   壊れたら消して make vault-init すればよい。バックアップに含めると二重管理になる。
#
# ⚠ tar は**使い捨てコンテナの中で**実行する（ADR 0036）。./data は Hermes の uid（既定 10000）
#   所有・700 なので、ホストユーザーからは読めない。sudo を使わないのは、この処理を
#   systemd --user timer から無人で走らせるため（ADR 0035 の「所有者は Hermes の uid ひとつ」
#   を崩さずに読む唯一の経路）。
#
# 使い方:   scripts/backup.sh            # host.env の BACKUP_DIR に作る
# ============================================================================
set -euo pipefail

cd "$(dirname "$0")/.."

# ホスト固有設定(退避先パス等)を読む。host.env が真・組込デフォルトはフォールバック。
# ⚠ 秘密は読まない（秘密は data/.env）。host.env はパス等だけ。
# shellcheck source=/dev/null
[ -f host.env ] && . ./host.env

BACKUP_DIR="${BACKUP_DIR:-./backups}"
KEEP="${KEEP:-14}"                       # 直近何世代を残すか
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="${BACKUP_DIR}/memex-data-${STAMP}.tar.gz"

# tar を走らせる使い捨てコンテナのイメージ。中身は tar さえあればよい。
# hermes のイメージを使い回さないのは、tar が入っている保証がないため（docs/hermes-notes.md）。
TAR_IMAGE="${TAR_IMAGE:-alpine:3}"

COMPOSE=(docker compose --env-file host.env)

# マウントガード: 退避先が載るべきマウントが外れていたら中止する。
# （未マウントだと空マウントポイント＝OSディスク側へ書き「退避したつもり」事故になる）
if [ -n "${BACKUP_MOUNT:-}" ] && command -v mountpoint >/dev/null 2>&1 \
   && ! mountpoint -q "$BACKUP_MOUNT"; then
  echo "ERROR: $BACKUP_MOUNT is not mounted; aborting backup" >&2
  exit 1
fi

# ⚠ ./data の存在を先に確かめる。docker の bind mount は**元が無いと勝手に作る**ので、
#   このガードが無いと空の data/ を tar して「退避したつもり」で終わる（上のマウントガードと同じ事故）。
if [ ! -d data ]; then
  echo "ERROR: ./data が無い。退避するものがない（make init → make up は済んでいるか）" >&2
  exit 1
fi

mkdir -p "$BACKUP_DIR"
BACKUP_ABS="$(cd "$BACKUP_DIR" && pwd)"   # -v は絶対パスしか受け取らない

# ⚠ 止めたまま抜けない。tar が失敗しても、途中で中断されても、必ず再開する。
#   （これが無いと、退避に失敗した夜から Hermes が停止したままになる。
#     compose の restart: unless-stopped は明示的な stop を上書きしない）
PAUSED=0
restart_hermes() {
  if [[ "$PAUSED" -eq 1 ]]; then
    echo "restarting hermes..."
    "${COMPOSE[@]}" start memex-agent || true
    PAUSED=0
  fi
}
trap restart_hermes EXIT

# 稼働中なら一時停止（停止できなくても続行：その場合は WAL を含めて取得する）
if "${COMPOSE[@]}" ps --status running 2>/dev/null | grep -q memex-agent; then
  echo "pausing hermes for a consistent snapshot..."
  "${COMPOSE[@]}" stop memex-agent
  PAUSED=1
fi

echo "creating ${OUT} ..."
# ./data を /snap/data として ro マウントし、**コンテナ内の root** で tar する。
# ホストユーザーには ./data（uid 10000・700）が読めないため（ADR 0035 / 0036）。
# `-C /snap data` にすることで、アーカイブの中身は従来どおり data/ 始まりになる
# （restore.sh がその形を前提にしている）。出来上がりは root 所有なので呼び出し元に落とす。
docker run --rm \
  -v "${PWD}/data:/snap/data:ro" \
  -v "${BACKUP_ABS}:/out" \
  "$TAR_IMAGE" \
  sh -c "tar czf '/out/memex-data-${STAMP}.tar.gz' -C /snap data \
         && chown $(id -u):$(id -g) '/out/memex-data-${STAMP}.tar.gz'"

restart_hermes

# 古い世代を掃除
ls -1t "${BACKUP_DIR}"/memex-data-*.tar.gz 2>/dev/null | tail -n +$((KEEP + 1)) | xargs -r rm -f

echo "done: ${OUT}"
echo "（任意）off-box へ: rsync -a ${OUT} user@host:/backups/"
