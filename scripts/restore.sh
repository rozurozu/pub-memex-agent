#!/usr/bin/env bash
# ============================================================================
# restore.sh — backup.sh が作った tar.gz から ./data を復元する。
#
# 使い方:   scripts/restore.sh backups/memex-data-YYYYmmdd-HHMMSS.tar.gz
#
# 既存の ./data は data.bak-<時刻> に退避してから復元する（誤操作の保険）。
# ★ vault は復元対象外。GitHub から clone し直す（make vault-init）。
#
# ⚠ 展開も**使い捨てコンテナの中**で行う（ADR 0036）。ホストユーザーの tar は所有者を復元
#   できないので、そのまま展開すると ./data がホスト所有になる。それは ADR 0035 で実際に
#   vault を壊したのと同じ状態（Hermes が自分のデータに書けない）。backup.sh と対で直している。
# ============================================================================
set -euo pipefail

cd "$(dirname "$0")/.."

# shellcheck source=/dev/null
[ -f host.env ] && . ./host.env
BACKUP_DIR="${BACKUP_DIR:-./backups}"
TAR_IMAGE="${TAR_IMAGE:-alpine:3}"       # backup.sh と揃えること

COMPOSE=(docker compose --env-file host.env)

ARCHIVE="${1:-}"
if [[ -z "$ARCHIVE" || ! -f "$ARCHIVE" ]]; then
  echo "usage: scripts/restore.sh <backup.tar.gz>" >&2
  echo "available (${BACKUP_DIR}):" >&2
  ls -1t "${BACKUP_DIR}"/memex-data-*.tar.gz 2>/dev/null >&2 || true
  exit 1
fi

# 安全のため停止
if "${COMPOSE[@]}" ps --status running 2>/dev/null | grep -q memex-agent; then
  echo "stopping hermes..."
  "${COMPOSE[@]}" stop memex-agent
fi

if [[ -d data ]]; then
  BAK="data.bak-$(date +%Y%m%d-%H%M%S)"
  echo "moving existing data -> ${BAK}"
  mv data "$BAK"
fi

echo "restoring from ${ARCHIVE} ..."
# アーカイブは data/ を含む構成。リポジトリのルートごと rw で渡すのは、`data/` という
# ディレクトリ自体を tar に作らせて**記録された所有者（Hermes の uid）を復元させる**ため。
# 先に mkdir すると、その top だけがホスト所有で残ってしまう。
ARCHIVE_ABS="$(cd "$(dirname "$ARCHIVE")" && pwd)/$(basename "$ARCHIVE")"
docker run --rm \
  -v "${ARCHIVE_ABS}:/in/archive.tar.gz:ro" \
  -v "${PWD}:/dst" \
  "$TAR_IMAGE" \
  tar xzf /in/archive.tar.gz -C /dst

echo "done. 'make up' で再開できる。"
echo "⚠ vault の所有者が合わなくなっている可能性がある。起動後に make vault-init を実行すること。"
echo "   書けるかどうかは make vault-check で確かめられる（ADR 0035）。"
