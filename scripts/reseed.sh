#!/usr/bin/env bash
# ============================================================================
# reseed.sh — 稼働中デプロイへ「種」(SOUL.md / config.yaml) を再投入する。
#
# ./data は make up（コンテナ起動）時に hermes イメージの s6 が uid 10000 所有・700 に
# 変える。そのためホストユーザーからは直接 cp できない（seed.sh は初回=ホスト所有時専用）。
# ここでは ./data の「現所有者」を引き継いで上書きし、Hermes を再起動して種を再読込させる。
#
# ★ data/.env は絶対に触らない（鍵・/sethome が書いた行の保護）。
# ★ scripts/agent/ は read-only マウントなので reseed 不要。ディレクトリごと bind mount して
#   いるため、git pull した時点でコンテナからも新しい中身が見える（再起動も不要）。
#
# 使い方:   scripts/reseed.sh        （= make reseed）
# ============================================================================
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ ! -e data ]]; then
  echo "ERROR: data/ が無い。初回は make init を先に実行すること。" >&2
  exit 1
fi

# ./data の現所有者(=コンテナ uid)を取得（GNU/BSD 両対応）。
uid="$(stat -c '%u' data 2>/dev/null || stat -f '%u' data)"
gid="$(stat -c '%g' data 2>/dev/null || stat -f '%g' data)"

echo "reseed: data/ 所有 uid=$uid gid=$gid を引き継いで SOUL.md / config.yaml を上書きする"

# install -o は coreutils の版によって数値 UID を名前として解決しようとし失敗する。
# cp で上書き → 数値指定が確実な chown で所有者を合わせる。
reseed_file() {  # src dst
  local src="$1" dst="$2"
  sudo cp "$src" "$dst"
  sudo chown "$uid:$gid" "$dst"
  sudo chmod 644 "$dst"
  echo "seeded: $src -> $dst"
}

reseed_file prompts/SOUL.md    data/SOUL.md
reseed_file config/config.yaml data/config.yaml

# SOUL.md は session 開始時に system prompt へ注入されるので、再起動で反映する。
echo "restart: Hermes を再起動して種を再読込する"
docker compose --env-file host.env restart memex-agent

echo
echo "完了。反映確認は make logs。data/.env は変更していない。"
