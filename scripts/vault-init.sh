#!/usr/bin/env bash
# ============================================================================
# vault-init.sh — memex vault の作業コピーを用意し、所有者をコンテナに合わせる。
#
# **2回実行する。** 理由は所有者の決まる順番。
#   1回目（make up の前）: VAULT_DIR に clone する。まだコンテナ uid が分からないので
#                          所有者はホストユーザーのまま。
#   2回目（make up の後）: ./data の所有者からコンテナ uid を読み取り、vault を chown する。
#                          これをやらないと Hermes が vault に書けない。
#
# **前提: data/.env に GITHUB_TOKEN が入っていること。** memex は private なので
# 初回の clone にも認証が要る（ADR 0021）。順番は make init → data/.env 編集 → ここ。
#
# 冪等。何度実行してもよい。
#
# ⚠ vault はバックアップ対象外。GitHub が正本なので、壊れたら消して clone し直せばよい。
# ============================================================================
set -euo pipefail

cd "$(dirname "$0")/.."

[[ -f host.env ]] || { echo "ERROR: host.env が無い。make init を先に実行すること。" >&2; exit 1; }
# shellcheck source=/dev/null
. ./host.env

: "${VAULT_DIR:?host.env の VAULT_DIR が未設定}"

# --- 1. clone -------------------------------------------------------------
if [[ -d "$VAULT_DIR/.git" ]]; then
  echo "skip  : $VAULT_DIR は既に git リポジトリ"
else
  : "${VAULT_REMOTE:?host.env の VAULT_REMOTE が未設定（clone 元が要る）}"
  if [[ "$VAULT_REMOTE" == git@* || "$VAULT_REMOTE" == ssh://* ]]; then
    echo "ERROR: VAULT_REMOTE は HTTPS で指定すること。認証は data/.env の GITHUB_TOKEN" >&2
    echo "       （ADR 0021）。" >&2
    exit 1
  fi
  # host.env を shell で読む都合上、値に < > があると黙って切り詰められる（init.sh 参照）。
  # 切り詰められた URL は https://github.com/ のような形になるので、ここで弾く。
  if [[ ! "$VAULT_REMOTE" =~ ^https://[^/]+/[^/]+/[^/]+ ]]; then
    echo "ERROR: VAULT_REMOTE が URL の形になっていない: $VAULT_REMOTE" >&2
    echo "       host.env に < > が残っていると値が切り詰められる。山括弧を外すこと。" >&2
    exit 1
  fi
  # 置き場だけ root で作って、すぐ自分の所有にする。**clone 自体は sudo でやらない。**
  # sudo で git を動かすと、トークンを sudo 越しに渡すことになる（argv に載ると ps で見える）。
  if [[ ! -d "$VAULT_DIR" ]]; then
    sudo mkdir -p "$VAULT_DIR"
    sudo chown "$(id -u):$(id -g)" "$VAULT_DIR"
  fi
  if [[ -n "$(ls -A "$VAULT_DIR" 2>/dev/null)" ]]; then
    echo "ERROR: $VAULT_DIR が空でないのに git リポジトリでもない。中身を確認すること。" >&2
    exit 1
  fi

  # ★ memex は private リポジトリなので、**初回の clone にも PAT が要る**（ADR 0021）。
  #   認証を渡さないと git が対話プロンプトを出して固まる。
  if [[ ! -f data/.env ]]; then
    echo "ERROR: data/.env が無い。先に make init を実行し、GITHUB_TOKEN を書くこと。" >&2
    exit 1
  fi
  GIT_TOKEN="$(sed -n 's/^GITHUB_TOKEN=//p' data/.env | head -n1 | tr -d "\"' \\r")"
  if [[ -z "$GIT_TOKEN" ]]; then
    echo "ERROR: data/.env の GITHUB_TOKEN が空。docs/adr/0021 の手順で PAT を作ること。" >&2
    exit 1
  fi
  export GIT_TOKEN
  export GIT_TERMINAL_PROMPT=0     # 認証に失敗したとき、プロンプトで固まらず落とす

  helper='!f() { echo username=x-access-token; echo "password=$GIT_TOKEN"; }; f'

  echo "clone : $VAULT_REMOTE -> $VAULT_DIR"
  if out=$(git -c credential.helper= -c "credential.helper=$helper" \
             clone "$VAULT_REMOTE" "$VAULT_DIR" 2>&1); then
    echo "${out//$GIT_TOKEN/***}"
  else
    echo "${out//$GIT_TOKEN/***}" >&2
    echo "ERROR: clone に失敗した。data/.env の GITHUB_TOKEN と host.env の VAULT_REMOTE を" >&2
    echo "       確認すること（PAT のリポジトリ選択に memex が入っているか）。" >&2
    exit 1
  fi
fi

# --- 2. 所有者をコンテナ uid に合わせる ------------------------------------
# コンテナ起動後、s6 が ./data を専用 uid（既定 10000）所有に変える。その値を写す。
if [[ ! -d data ]]; then
  echo "note  : data/ がまだ無い。make up の後にもう一度 make vault-init を実行すること。"
  exit 0
fi

uid="$(stat -c '%u' data 2>/dev/null || stat -f '%u' data)"
gid="$(stat -c '%g' data 2>/dev/null || stat -f '%g' data)"

if [[ "$uid" == "$(id -u)" ]]; then
  # 全角文字の直前の変数参照は必ず ${} で囲むこと。囲まないと、環境によっては
  # bash が直後の全角括弧まで変数名に含めてしまい "unbound variable" で落ちる
  # （macOS の bash 3.2 で実際に踏んだ。libc の isalnum 依存で環境差がある）。
  echo "note  : data/ はまだホスト所有（uid=${uid}）。コンテナを一度も起動していない。"
  echo "        make up の後にもう一度 make vault-init を実行すること。"
  exit 0
fi

# root 所有の data/ を写すと vault 全体が root になり、Hermes が何ひとつ書けなくなる。
# s6 の降格が終わる前に叩いたか、root で exec して data を汚したかのどちらか（ADR 0035）。
if [[ "$uid" == "0" ]]; then
  echo "ERROR: data/ が root 所有になっている。これを vault に写すと Hermes が書けなくなる。" >&2
  echo "       make logs で s6 の降格を確認し、直してから再実行すること。" >&2
  exit 1
fi

# ⚠ **ルートの所有者だけを見ると、中身だけがずれている状態を見逃す。**
#   root で exec した hermes / git が作ったサブディレクトリだけ root 所有、という壊れ方を
#   実際に踏んだ（ADR 0035）。1件でも違えば chown -R し直す。-quit があるので全走査しない。
stray="$(sudo find "$VAULT_DIR" \( ! -uid "$uid" -o ! -gid "$gid" \) -print -quit)"
if [[ -n "$stray" ]]; then
  echo "chown : $VAULT_DIR -> uid=$uid gid=${gid}（所有者のずれを検出: ${stray}）"
  sudo chown -R "$uid:$gid" "$VAULT_DIR"
else
  echo "skip  : $VAULT_DIR は隅々まで uid=$uid gid=$gid 所有"
fi

# --- 3. 本当に書けるかを確かめる --------------------------------------------
# 所有者を合わせただけでは足りない。mode のほうが落ちていることもある。
# **Hermes と同じ uid に降りて** touch する。`docker exec` は既定で root で入るので、
# -u を付けずに確認すると root の万能権限で素通りし、検査にならない（ADR 0035）。
COMPOSE=(docker compose --env-file host.env)

if ! "${COMPOSE[@]}" exec -T memex-agent true 2>/dev/null; then
  echo
  echo "note  : コンテナに exec できない（未起動）。make up の後に  make vault-check  で確認すること。"
  exit 0
fi

echo
echo "verify: uid=$uid で vault に書けるかを確認する"
if "${COMPOSE[@]}" exec -u "$uid:$gid" -T memex-agent sh -lc '
      for d in /opt/memex /opt/memex/thoughts /opt/memex/thoughts/raw /opt/memex/.git; do
        [ -d "$d" ] || continue
        touch "$d/.wtest" 2>/dev/null || { echo "NG: $d" >&2; exit 1; }
        rm -f "$d/.wtest"
      done'; then
  echo "ok    : 書ける"
else
  echo "ERROR: 所有者は合わせたのに書けない。mode を確認すること:" >&2
  echo "         ls -ld $VAULT_DIR $VAULT_DIR/thoughts $VAULT_DIR/thoughts/raw" >&2
  echo "       ディレクトリに owner の w が無いと書けない（例: 2755 → 2775 か、chmod u+w）。" >&2
  exit 1
fi

echo
echo "完了。状態を見る:  make sync-check"
