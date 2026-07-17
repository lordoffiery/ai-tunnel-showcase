#!/usr/bin/env bash
# Периодический mtr до заданных целей → prom textfile (per-hop loss/RTT).
# Локализует, НА КАКОМ хопе теряется трафик на трансграничном участке.
# Цели передаются как "ip=label" парами в аргументах.
#   mtr_metrics.sh EXIT_SERVER_IP=yc_fi 1.1.1.1=yc_cf
OUT=/var/lib/node_exporter/textfile/aitunnel_mtr.prom
TMP="$(mktemp "${OUT}.XXXX")"
{
  echo '# HELP aitunnel_mtr_hop_loss_percent per-hop packet loss on path to target'
  echo '# TYPE aitunnel_mtr_hop_loss_percent gauge'
  echo '# HELP aitunnel_mtr_hop_rtt_ms per-hop avg RTT on path to target'
  echo '# TYPE aitunnel_mtr_hop_rtt_ms gauge'
  echo '# HELP aitunnel_mtr_path_loss_percent end-to-end loss to target (last hop)'
  echo '# TYPE aitunnel_mtr_path_loss_percent gauge'
  echo '# HELP aitunnel_mtr_path_rtt_ms end-to-end avg RTT to target (last hop)'
  echo '# TYPE aitunnel_mtr_path_rtt_ms gauge'
  echo '# HELP aitunnel_mtr_path_jitter_ms end-to-end RTT stddev to target (last hop, 10 пакетов)'
  echo '# TYPE aitunnel_mtr_path_jitter_ms gauge'
  for pair in "$@"; do
    ip="${pair%%=*}"; seg="${pair##*=}"
    # mtr -r отчёт, -n без DNS, -c 10 пакетов. Колонки: Host Loss% Snt Last Avg Best Wrst StDev
    mtr -rn -c 50 -i 0.5 "$ip" 2>/dev/null | awk -v seg="$seg" -v ip="$ip" '
      /^ *[0-9]+\.\|--/ {
        gsub(/\.\|--/,"",$1); hop=$1+0; host=$2;
        loss=$3; gsub(/%/,"",loss); avg=$6; stdev=$9;
        printf "aitunnel_mtr_hop_loss_percent{segment=\"%s\",target=\"%s\",hop=\"%d\",host=\"%s\"} %s\n", seg, ip, hop, host, loss;
        printf "aitunnel_mtr_hop_rtt_ms{segment=\"%s\",target=\"%s\",hop=\"%d\",host=\"%s\"} %s\n", seg, ip, hop, host, avg;
        last_loss=loss; last_avg=avg; last_stdev=stdev;
      }
      END {
        printf "aitunnel_mtr_path_loss_percent{segment=\"%s\",target=\"%s\"} %s\n", seg, ip, last_loss;
        printf "aitunnel_mtr_path_rtt_ms{segment=\"%s\",target=\"%s\"} %s\n", seg, ip, last_avg;
        printf "aitunnel_mtr_path_jitter_ms{segment=\"%s\",target=\"%s\"} %s\n", seg, ip, last_stdev;
      }'
  done
} > "$TMP"
chmod 644 "$TMP"; mv "$TMP" "$OUT"
