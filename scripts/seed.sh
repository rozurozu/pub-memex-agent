#!/usr/bin/env bash
# ============================================================================
# seed.sh — リポジトリの「種」(SOUL.md / config.yaml) を ./data へ初回コピーする。
#
# ./data は /opt/data にマウントされ Hermes が読む。Hermes 自身が後から config.yaml を
# 編集することがあるため、**既に存在する場合は上書きしない**。上書きは --force。
#
# ⚠ scripts/agent/ は種ではない。read-only マウントなのでコピーしない（ADR 0022）。
# ============================================================================
set -euo pipefail

cd "$(dirname "$0")/.."

FORCE=0
[[ "${1:-}" == "--force" ]] && FORCE=1

mkdir -p data

# data/ がコンテナ(uid≠自分)所有で書けないときは、稼働デプロイ向けの reseed へ誘導する。
# （make up 後は s6 が ./data を uid 10000・700 にするため、ホストからは直接書けない）
if [[ -e data && ( ! -w data || ! -x data ) ]]; then
  owner=$(stat -c '%u' data 2>/dev/null || stat -f '%u' data)
  echo "data/ は uid=$owner 所有で書き込めない（コンテナ稼働中の想定）。" >&2
  echo "稼働中デプロイへ種を更新するには:  make reseed" >&2
  exit 1
fi

copy_seed() {
  local src="$1" dst="$2"
  if [[ -f "$dst" && "$FORCE" -eq 0 ]]; then
    echo "skip  : $dst は既に存在（--force で上書き）"
  else
    cp "$src" "$dst"
    echo "seeded: $src -> $dst"
  fi
}

copy_seed prompts/SOUL.md     data/SOUL.md
copy_seed config/config.yaml  data/config.yaml

# 秘密の置き場は data/.env（Hermes がネイティブに読む）。テンプレを初回だけ置く。
# ★ --force でも data/.env は絶対に上書きしない（鍵や /sethome が書いた行を壊さないため）。
if [[ -f data/.env ]]; then
  echo "skip  : data/.env は既存（鍵保護のため --force でも上書きしない）"
else
  cp .env.example data/.env
  chmod 600 data/.env
  echo "seeded: .env.example -> data/.env"
fi

echo
echo "完了。次にやること:"
echo "  1) data/.env の OPENAI_API_KEY / GITHUB_TOKEN / DISCORD_* を実値に編集"
echo "  2) make vault-init  →  make up  →  make vault-init（所有者合わせのため2回目）"
echo "  3) cron の登録は config/cron/jobs.md を参照"
