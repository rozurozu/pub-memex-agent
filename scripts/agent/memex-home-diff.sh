#!/bin/sh
# ============================================================================
# memex-home-diff.sh — 前回通知した時点からの HOME.md の差分を出す。
#
# ★ これは「コンテナの中で Hermes が叩く」スクリプト（ADR 0022）。
#
#   使い方:  /opt/bin/memex-home-diff.sh          差分を出して通知位置を進める
#            /opt/bin/memex-home-diff.sh --peek   差分を出すだけ（位置を進めない）
#   呼ぶのは 08:00 の日次通知のときだけ。
#
# ADR 0006 は「前日のコミットとの比較」だが、素直に HEAD~1 にすると MacBook から
# 人間が push した（ADR 0012）だけで壊れる。前回通知した位置を記録して、そこから比較する。
# 変更が無かった日は空になる（同じ差分を二度出さない）。
#
# 差分にフィルタはかけない。HOME.md の diff はそのまま全部出す（ADR 0006）。
# ============================================================================
set -eu

VAULT=/opt/memex
# vault ルートからの相対パス。thoughts/ は Hermes の領域（ADR 0027 / 0028）。
HOME_MD=thoughts/HOME.md
MARK=/opt/data/memex-last-notified

PEEK=0
[ "${1:-}" = "--peek" ] && PEEK=1

die() { echo "ERROR: $*" >&2; exit 1; }

command -v git >/dev/null 2>&1 || die "コンテナに git が無い"
[ -d "$VAULT/.git" ] || die "$VAULT が git リポジトリではない"

head=$(git -C "$VAULT" rev-parse HEAD)

prev=""
if [ -f "$MARK" ]; then
  prev=$(tr -d " \\r\\n" < "$MARK")
fi

if [ -n "$prev" ] && git -C "$VAULT" cat-file -e "${prev}^{commit}" 2>/dev/null; then
  git -C "$VAULT" --no-pager diff --no-color "$prev" "$head" -- "$HOME_MD"
elif [ -n "$prev" ]; then
  # 記録した位置が消えている（履歴を書き換えた等）。黙って直近1件に落とす。
  echo "# 前回の通知位置 ${prev} が履歴に無い。直近のコミットとの差分を出す。"
  git -C "$VAULT" --no-pager diff --no-color HEAD~1 "$head" -- "$HOME_MD"
else
  echo "# 初回。比較対象が無いので差分は出せない。"
fi

if [ "$PEEK" -eq 0 ]; then
  printf '%s\n' "$head" > "$MARK"
fi
