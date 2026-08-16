#!/usr/bin/env bash
# ============================================================================
# firewall.sh — egress 牢（ホスト側 / Linux）
#
# 目的: 自己改善エージェントのコンテナから、LAN(RFC1918) とホストへの通信を遮断する。
#       公開インターネット(Sakana API / Discord / GitHub) は許可する。
#
# 方式: Docker のフィルタ用チェイン DOCKER-USER に、memex 専用ネットワークの
#       subnet 発のトラフィックのうち RFC1918 宛を DROP するルールを入れる。
#       DNS と established/related は許可。
#
# 使い方:
#   1) compose を一度 up して専用ネットワークを作る
#   2) SUBNET を確認:  make subnet
#   3) その値を入れて root で実行:  sudo make firewall SUBNET=172.19.0.0/16
#
# ⚠ nerdhealth-agent と同居する場合、こちらは memex-agent_memex-net の subnet を指定する。
#   両方のネットワークにそれぞれ入れること（1回では片方しか塞げない）。
#
# 永続化: Debian では iptables-persistent / nftables.service で保存する
#         （再起動・docker 再起動でルールが消えないよう運用に組み込む）。
# ============================================================================
set -euo pipefail

SUBNET="${SUBNET:?コンテナ subnet を SUBNET=... で指定（make subnet で確認）}"

ipt() { iptables -w "$@"; }

# 既存の同等ルールを消してから入れ直す（冪等化）
flush_existing() {
  while ipt -C DOCKER-USER -s "$SUBNET" -d "$1" -j DROP 2>/dev/null; do
    ipt -D DOCKER-USER -s "$SUBNET" -d "$1" -j DROP
  done
}

# --- DNS と established/related は許可（DROP より前に置く） ------------------
ipt -C DOCKER-USER -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN 2>/dev/null || \
  ipt -I DOCKER-USER 1 -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN

# --- RFC1918(LAN/ホスト) 宛を DROP -----------------------------------------
for net in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16; do
  flush_existing "$net"
  ipt -A DOCKER-USER -s "$SUBNET" -d "$net" -j DROP
  echo "DROP: ${SUBNET} -> ${net}"
done

echo
echo "適用済み。確認:  iptables -L DOCKER-USER -n --line-numbers"
echo "テスト:  docker compose --env-file host.env exec memex-agent sh -lc \\"
echo "           'curl -m5 http://192.168.0.1 ; curl -m5 https://api.github.com'"
echo "         （前者=失敗 / 後者=接続 が期待値）"
