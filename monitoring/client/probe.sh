#!/usr/bin/env bash
# Клиентский зонд участка "я": ICMP-пинг прямого пути до RU-relay и DE-VPS,
# считает loss/RTT/jitter, метит режимом туннеля (mode) и кладёт prom-метрики в
# textfile node_exporter'а на RU по SSH (RU скрейпит локально → Grafana на DE).
#   client_yc  — я → YC вход (last-mile + ТСПУ)
#   client_fi  — я → Helsinki прямой (baseline; в full ICMP=0, фильтруем)
# e2e через туннель меряем server-side как я→RU + RU→DE. Раз в 60с. iPhone — нет.
set -u
YC=ENTRY_SERVER_IP
FI=EXIT_SERVER_IP
KEY="${AITUNNEL_SSH_KEY:-$HOME/.ssh/id_ed25519}"
HOST=$(hostname -s 2>/dev/null | tr -cd 'A-Za-z0-9_-'); HOST=${HOST:-client}

# Режим туннеля через Clash API (селекторы ai/rest -> direct|gateway):
#   full = rest:gateway -> я->DE идёт ЧЕРЕЗ туннель; ai/idle/off -> я->DE НАПРЯМУЮ
tunnel_mode() {
  local now rest ai
  now() { curl -s --max-time 3 "http://127.0.0.1:9090/proxies/$1" 2>/dev/null \
            | python3 -c 'import sys,json;print(json.load(sys.stdin).get("now",""))' 2>/dev/null; }
  rest=$(now rest); ai=$(now ai)
  if [ "$rest" = gateway ]; then echo full
  elif [ "$ai" = gateway ]; then echo ai
  elif [ -n "$rest" ]; then echo idle
  else echo off; fi
}
MODE=$(tunnel_mode)

# ICMP-пинг прямого пути. Валиден в off/ai/idle (трафик мимо туннеля); в full
# туннель ICMP не несёт -> 0 (на дашборде фильтруем mode!=full). e2e через туннель
# не меряем с клиента -> server-side как я->RU + RU->DE.
probe() { # ip segment  → печатает prom-строки
  local ip=$1 seg=$2 out loss stats avg jit succ
  out=$(ping -c 10 -t 20 "$ip" 2>/dev/null)
  loss=$(printf '%s' "$out" | grep -oE '[0-9.]+% packet loss' | grep -oE '^[0-9.]+')
  stats=$(printf '%s' "$out" | grep -oE '[0-9.]+/[0-9.]+/[0-9.]+/[0-9.]+')
  avg=$(printf '%s' "$stats" | cut -d/ -f2)
  jit=$(printf '%s' "$stats" | cut -d/ -f4)
  [ -z "$loss" ] && loss=100
  if [ -n "$avg" ]; then succ=1; else succ=0; avg=0; jit=0; fi
  printf 'aitunnel_client_loss_percent{segment="%s",host="%s",mode="%s"} %s\n' "$seg" "$HOST" "$MODE" "$loss"
  printf 'aitunnel_client_rtt_ms{segment="%s",host="%s",mode="%s"} %s\n'      "$seg" "$HOST" "$MODE" "$avg"
  printf 'aitunnel_client_jitter_ms{segment="%s",host="%s",mode="%s"} %s\n'   "$seg" "$HOST" "$MODE" "$jit"
  printf 'aitunnel_client_success{segment="%s",host="%s",mode="%s"} %s\n'     "$seg" "$HOST" "$MODE" "$succ"
}

TMP=$(mktemp)
{
  echo '# HELP aitunnel_client_rtt_ms client-side ping RTT (avg) per segment, direct path'
  echo '# TYPE aitunnel_client_rtt_ms gauge'
  echo '# HELP aitunnel_client_loss_percent client-side packet loss per segment'
  echo '# TYPE aitunnel_client_loss_percent gauge'
  echo '# HELP aitunnel_client_jitter_ms client-side RTT stddev per segment'
  echo '# TYPE aitunnel_client_jitter_ms gauge'
  echo '# HELP aitunnel_client_success client-side probe got replies (1/0)'
  echo '# TYPE aitunnel_client_success gauge'
  probe "$YC" client_yc
  probe "$FI" client_fi
} > "$TMP"

# Доставка в textfile node_exporter на RU (через SSH-ключ)
ssh -i "$KEY" -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new yc-user@"$YC" \
  "cat > /var/lib/node_exporter/textfile/client_${HOST}.prom" < "$TMP"
rm -f "$TMP"
