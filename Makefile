# memex-agent — 運用ショートカット
#   docker compose のサービス名は memex-agent。コンテナ名は memex（nerdhealth-agent と同居可）。
#   使い方:  make            # ヘルプ
#            make init / make up / make vault-init / make logs ...
#
#   ⚠ compose は host.env を --env-file で読む（VAULT_DIR の展開に要る）。
#     そのため host.env が全ての前提。**手で作る**（cp host.env.example host.env）。
#     make init は雛形を作らない側で、無ければエラーで止まる（理由は scripts/init.sh）。

# host.env が無いと --env-file でエラーになるため、雛形が無い段階でも make help は通す。
COMPOSE := docker compose --env-file host.env
SERVICE := memex-agent
NET     := memex-agent_memex-net
UNIT_DIR := $(HOME)/.config/systemd/user

# --- コンテナに入るときの uid（ADR 0035）------------------------------------
# ⚠ `docker exec` は既定で **root** で入る。イメージの USER は root のままで、s6 が
#   降格させるのは起動時の本体プロセスだけ。後から exec する側はそれを引き継がない。
#   root のまま hermes / git を動かすと、作られたファイルが root 所有になり、
#   **本体の Hermes(uid 10000) が二度と書けなくなる。** 実際にこれで vault が壊れた。
#   ./data の所有者が Hermes の uid そのものなので、そこから読んで -u に渡す。
VAULT_UID := $(shell stat -c '%u' data 2>/dev/null || stat -f '%u' data 2>/dev/null)
VAULT_GID := $(shell stat -c '%g' data 2>/dev/null || stat -f '%g' data 2>/dev/null)
ASUSER    := -u $(VAULT_UID):$(VAULT_GID)

# コンテナに入る前に、降格先の uid が読めているかを確かめる。
# 読めないまま exec すると黙って root で入り、気づかないうちに所有者を汚す。
.PHONY: require-uid
require-uid:
	@test -n "$(VAULT_UID)" || { \
	  echo "ERROR: data/ の所有者を読めない。make up を先に実行すること。" >&2; exit 1; }
	@test "$(VAULT_UID)" != "0" || { \
	  echo "ERROR: data/ が root 所有になっている（s6 の降格が効いていない）。" >&2; \
	  echo "       このまま exec すると vault まで root 所有で汚れる。make logs で確認すること。" >&2; \
	  exit 1; }

.DEFAULT_GOAL := help

.PHONY: help
help: ## このヘルプを表示
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
	  | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

# --- ライフサイクル ---------------------------------------------------------
.PHONY: init
init: ## 初期化: バックアップ先作成 + ./data へ種をコピー（先に host.env を作っておくこと）
	scripts/init.sh

.PHONY: seed
seed: ## 種(SOUL.md/config.yaml)を ./data へコピー（既存は上書きしない）
	scripts/seed.sh

.PHONY: reseed
reseed: ## 稼働デプロイへ種(SOUL.md/config.yaml)を再投入（data はコンテナ所有のまま・要sudo）
	scripts/reseed.sh

.PHONY: vault-init
vault-init: ## vault を clone し、所有者をコンテナ uid に合わせる（up の前後で2回実行する）
	scripts/vault-init.sh

.PHONY: up
up: ## 起動（バックグラウンド）
	$(COMPOSE) up -d

.PHONY: down
down: ## 停止・コンテナ削除（./data と vault は残る）
	$(COMPOSE) down

.PHONY: restart
restart: ## 再起動
	$(COMPOSE) restart $(SERVICE)

.PHONY: ps
ps: ## 状態表示
	$(COMPOSE) ps

.PHONY: logs
logs: ## ログ追従（Ctrl-C で抜ける）
	$(COMPOSE) logs -f $(SERVICE)

.PHONY: pull
pull: ## イメージ更新（更新後は make up で再作成）
	$(COMPOSE) pull

# --- 操作 -------------------------------------------------------------------
# ⚠ `setup` ターゲットは意図的に置いていない（ADR 0023）。
#   `hermes setup` の対話ウィザードが書くのは .env と config.yaml の2つだけで、
#   どちらも scripts/seed.sh が種から置いている。走らせると provider の設定を
#   丸ごと差し替えられる恐れがあるほうが問題。どうしても要るときは直接:
#     docker compose --env-file host.env run --rm memex-agent setup

.PHONY: chat
chat: require-uid ## コンソールで Hermes と対話（ターミナルUI・Ctrl-C で抜ける）
	$(COMPOSE) exec $(ASUSER) $(SERVICE) hermes

.PHONY: shell
shell: require-uid ## コンテナ内シェルに入る（Hermes と同じ uid で入る）
	$(COMPOSE) exec $(ASUSER) $(SERVICE) sh

# ⚠ root で入りたくなったら、それは何かを壊す直前かもしれない。読むだけなら害はないが、
#   **root のまま vault や /opt/data に書かないこと**（ADR 0035）。どうしても要るときは:
#     docker compose --env-file host.env exec -u 0 memex-agent sh

.PHONY: hermes
hermes: require-uid ## 任意の hermes コマンド。例: make hermes ARGS="cron list"
	$(COMPOSE) exec $(ASUSER) $(SERVICE) hermes $(ARGS)

.PHONY: cron-install
cron-install: ## 1日のリズム(cron 4本)を登録。プロンプトの正本は config/cron/*.txt
	scripts/cron-install.sh

.PHONY: cron-list
cron-list: require-uid ## 登録済み cron ジョブ一覧
	$(COMPOSE) exec $(ASUSER) $(SERVICE) hermes cron list

# ⚠ 手でコンテナに入って hermes cron create を叩かないこと。長い日本語プロンプトを sh に
#   貼ると継続行と全角文字が混ざって壊れる。詳細は config/cron/jobs.md。

# --- vault の同期 -----------------------------------------------------------
# 4つある。**GitHub に反映するのは sync-now だけ。**
#   vault-check Hermes の uid で書けるか試す。touch してすぐ消す
#   sync-check  読むだけ。状態を見る
#   sync-pull   取り込むだけ。GitHub → コンテナの vault
#   sync-now    27:00 と同じ処理を今すぐ1回。commit → pull → push

.PHONY: sync-check
sync-check: require-uid ## vault の状態を見る（読むだけ。何も変えない）
	$(COMPOSE) exec $(ASUSER) $(SERVICE) sh -lc \
	  'echo "uid=$$(id -u) gid=$$(id -g)" && echo "HERMES_WRITE_SAFE_ROOT=$$HERMES_WRITE_SAFE_ROOT" && command -v git && git -C /opt/memex status --short && git -C /opt/memex log --oneline -3'

.PHONY: vault-check
vault-check: require-uid ## Hermes の uid で vault に本当に書けるか試す（書いてすぐ消す）
	@echo "check : uid=$(VAULT_UID) gid=$(VAULT_GID) で書けるかを試す"
	@$(COMPOSE) exec $(ASUSER) -T $(SERVICE) sh -lc '\
	  fail=0; \
	  for d in /opt/memex /opt/memex/thoughts /opt/memex/thoughts/raw /opt/memex/.git; do \
	    if [ ! -d "$$d" ]; then echo "miss : $$d が無い"; continue; fi; \
	    if touch "$$d/.wtest" 2>/dev/null; then \
	      rm -f "$$d/.wtest"; echo "ok   : $$d"; \
	    else \
	      echo "NG   : $$d"; ls -ldn "$$d"; fail=1; \
	    fi; \
	  done; \
	  [ "$$fail" -eq 0 ] || { \
	    echo; \
	    echo "→ 所有者がずれている。ホストで  make vault-init  を実行すること（ADR 0035）"; \
	    exit 1; }'

.PHONY: sync-pull
sync-pull: require-uid ## GitHub から取り込むだけ（commit も push もしない）
	$(COMPOSE) exec $(ASUSER) $(SERVICE) /opt/bin/memex-sync.sh --pull-only

.PHONY: sync-now
sync-now: require-uid ## 27:00 と同じ同期を今すぐ1回（⚠ 未コミットの変更があれば本当に commit & push される）
	$(COMPOSE) exec $(ASUSER) $(SERVICE) /opt/bin/memex-sync.sh "chore: 手動同期"

# --- 安全境界 / バックアップ -----------------------------------------------
.PHONY: subnet
subnet: ## コンテナネットワークの subnet を表示（firewall 用）
	docker network inspect $(NET) -f '{{(index .IPAM.Config 0).Subnet}}'

.PHONY: firewall
firewall: ## egress 牢を適用。例: sudo make firewall SUBNET=172.19.0.0/16
	sudo SUBNET=$(SUBNET) scripts/firewall.sh

.PHONY: backup
backup: ## ./data をバックアップ（停止→tar→再開）。vault は対象外（GitHub が正本）
	scripts/backup.sh

.PHONY: restore
restore: ## バックアップから復元。例: make restore FILE=backups/xxx.tar.gz
	scripts/restore.sh $(FILE)

.PHONY: backup-timer
backup-timer: ## 夜間自動バックアップ(systemd user timer)を導入・有効化
	mkdir -p "$(UNIT_DIR)"
	sed 's|@WORKDIR@|$(CURDIR)|g' systemd/memex-backup.service > "$(UNIT_DIR)/memex-backup.service"
	cp systemd/memex-backup.timer "$(UNIT_DIR)/memex-backup.timer"
	systemctl --user daemon-reload
	systemctl --user enable --now memex-backup.timer
	@echo "ok: 確認は  systemctl --user list-timers | grep memex-backup"
	@echo "   未ログインでも動かすには一度だけ:  sudo loginctl enable-linger $$USER"
