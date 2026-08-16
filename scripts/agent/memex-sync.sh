#!/bin/sh
# ============================================================================
# memex-sync.sh — vault をコミットして GitHub に反映する。
#
# ★ これは「コンテナの中で Hermes が叩く」スクリプト。ホストからは叩かない。
#   リポジトリの scripts/agent/ が /opt/bin に read-only でマウントされている（ADR 0022）。
#
#   使い方:  /opt/bin/memex-sync.sh "thoughts: 2026-08-09"    commit → pull → push
#            /opt/bin/memex-sync.sh --pull-only               取り込むだけ
#
#   Hermes が呼ぶのは 27:00 の締めのときだけ。コミットは1日1回（ADR 0006 / 0017）。
#   --pull-only は**人間が運用で使う**（make sync-pull）。コミットも push もしない。
#
# ⚠ /opt/memex は **vault ルート**（ADR 0027）。git 操作はここで行い、コミットも vault 全体を
#   対象にする。Hermes が書き換えるのは thoughts/ だけだが、MacBook 側で llmwiki/ に加えられた
#   変更は既にあちらでコミット済みなので、この add -A が巻き込むことはない。
#
# 認証は data/.env の GITHUB_TOKEN（memex リポジトリだけに絞った fine-grained PAT / ADR 0021）。
# トークンは remote URL にも argv にも載せない。credential helper 経由で子プロセスの
# 環境変数から読ませ、出力に混ざった場合も伏せる。Hermes は実行結果を Discord に流すため。
# ============================================================================
set -eu

VAULT=/opt/memex
ENV_FILE=/opt/data/.env

# --pull-only なら commit と push を飛ばして、取り込むだけにする。
PULL_ONLY=0
if [ "${1:-}" = "--pull-only" ]; then
  PULL_ONLY=1
  MSG=""
else
  MSG="${1:-thoughts: 日次の更新}"
fi

die() { echo "ERROR: $*" >&2; exit 1; }

command -v git >/dev/null 2>&1 \
  || die "コンテナに git が無い。イメージを確認すること（memex は git 前提で組んである）"
[ -d "$VAULT/.git" ] \
  || die "$VAULT が git リポジトリではない。ホストで make vault-init を実行すること"
[ -f "$ENV_FILE" ] || die "$ENV_FILE が無い"

# PAT は英数字とアンダースコアのみ。囲みのクォート・空白・CR を落として取り出す。
GIT_TOKEN=$(sed -n 's/^GITHUB_TOKEN=//p' "$ENV_FILE" | head -n1 | tr -d "\"' \\r")
[ -n "$GIT_TOKEN" ] \
  || die "GITHUB_TOKEN が $ENV_FILE に無い。docs/adr/0021 の手順で fine-grained PAT を作ること"
export GIT_TOKEN

# cron から呼ばれるので、対話プロンプトで固まることが絶対にあってはならない。
GIT_EDITOR=true
GIT_TERMINAL_PROMPT=0
export GIT_EDITOR GIT_TERMINAL_PROMPT

HELPER='!f() { echo username=x-access-token; echo "password=$GIT_TOKEN"; }; f'

# 出力からトークンを伏せる（万一 URL 等に混ざっても Discord に流れないように）。
scrub() { sed "s|$GIT_TOKEN|***|g"; }

emit() { [ -n "$1" ] && printf '%s\n' "$1" | scrub; return 0; }

# credential.helper= の空指定で継承済みヘルパーを一度クリアしてから自前のを足す。
run_git() {
  if out=$(git -c credential.helper= -c "credential.helper=$HELPER" "$@" 2>&1); then
    emit "$out"
    return 0
  fi
  emit "$out"
  return 1
}

cd "$VAULT"

# 前回の rebase が途中で止まっていたら畳んでから始める。
# 放置すると翌晩以降も毎回失敗し、原因が「今夜の変更」に見えてしまう。
if [ -d .git/rebase-merge ] || [ -d .git/rebase-apply ]; then
  echo "warn: 前回の rebase が途中で止まっていた。abort して仕切り直す。"
  git rebase --abort >/dev/null 2>&1 || true
fi

branch=$(git symbolic-ref --short -q HEAD || echo main)

# --- 1. コミット（変更が無ければ飛ばす） -----------------------------------
if [ "$PULL_ONLY" -eq 1 ]; then
  echo "pull-only: コミットと push は行わない"
elif [ -n "$(git status --porcelain)" ]; then
  git add -A
  git commit -q -m "$MSG"
  echo "committed: $(git log -1 --format='%h %s')"
else
  echo "no local changes"
fi

# --- 2. リモートを取り込む（MacBook からの push に備える / ADR 0012）-------
in_rebase() { [ -d .git/rebase-merge ] || [ -d .git/rebase-apply ]; }

# thoughts/HOME.md だけの衝突は Hermes 側を採用して続行する。
# HOME.md は毎日まるごと再生成される導出物で、人間が編集しても消える前提（ADR 0012）。
# rebase 中は「適用しようとしている側」が Hermes なので --theirs が Hermes の版になる。
HOME_MD=thoughts/HOME.md

resolve_home_conflict() {
  [ "$(git diff --name-only --diff-filter=U)" = "$HOME_MD" ] || return 1
  echo "warn: $HOME_MD が衝突した。導出物なので Hermes の版を採用して続行する（ADR 0012）。"
  git checkout --theirs -- "$HOME_MD" || return 1
  git add "$HOME_MD" || return 1
  git rebase --continue >/dev/null 2>&1 || return 1
}

if ! run_git pull --rebase --autostash origin "$branch"; then
  tries=0
  while in_rebase && [ "$tries" -lt 10 ]; do
    tries=$((tries + 1))
    resolve_home_conflict || break
  done

  if in_rebase; then
    # 途中状態を残さない。残すと翌晩以降も毎回失敗し、原因が今夜の変更に見えてしまう。
    # ローカルのコミットは残るので、衝突を解消すればまとめて push される。
    git rebase --abort >/dev/null 2>&1 || true
    die "pull --rebase に失敗した。rebase は畳んだのでリポジトリは壊れていないが、
        **衝突が解消するまで push は止まる**（ローカルのコミットは残してある）。
        MacBook 側の変更と衝突している。人間が vault で解消する必要がある。"
  fi
  echo "recovered: 衝突を解消して rebase を完了した"
fi

# --- 3. push ---------------------------------------------------------------
if [ "$PULL_ONLY" -eq 1 ]; then
  echo "pulled: $(git log -1 --format='%h %s')"
  exit 0
fi

run_git push origin "$branch" \
  || die "push に失敗した。GITHUB_TOKEN の期限切れ・権限不足を疑うこと（ADR 0021）"

echo "pushed: $(git log -1 --format='%h %s') -> origin/$branch"
