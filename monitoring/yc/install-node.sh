#!/usr/bin/env bash
# Установка серверной части мониторинга на VPS (Ubuntu, 1GB RAM):
#   - swap-файл 1G (подушка от OOM на 1GB)
#   - лимит journald 100M (диск 30G не пухнет логами)
#   - node_exporter (bind 127.0.0.1:9100 — НЕ наружу, скрейп через SSH-туннель)
#   - textfile-метрики туннеля (sing-box active / порт / активные peer'ы)
# Идемпотентно: повторный прогон безопасен. Туннель sing-box НЕ трогает.
set -euo pipefail

NE_VER="1.8.2"

echo "### 1. swap 1G"
if swapon --show | grep -q .; then
  echo "  swap уже есть, пропускаю"
else
  fallocate -l 1G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=1024 status=none
  chmod 600 /swapfile
  mkswap /swapfile >/dev/null
  swapon /swapfile
  grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  echo "  swap включён"
fi
# своп только под реальным давлением
sysctl -wq vm.swappiness=10
grep -q '^vm.swappiness' /etc/sysctl.conf || echo 'vm.swappiness=10' >> /etc/sysctl.conf

echo "### 2. journald лимит 100M"
mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/size.conf <<'EOF'
[Journal]
SystemMaxUse=100M
SystemMaxFileSize=20M
EOF
systemctl restart systemd-journald

echo "### 3. conntrack (для подсчёта peer'ов)"
command -v conntrack >/dev/null 2>&1 || { apt-get update -qq && apt-get install -y -qq conntrack; }

echo "### 4. node_exporter v${NE_VER}"
id node_exporter >/dev/null 2>&1 || useradd -rs /bin/false node_exporter
cd /tmp
curl -fsSL -o ne.tar.gz "https://github.com/prometheus/node_exporter/releases/download/v${NE_VER}/node_exporter-${NE_VER}.linux-amd64.tar.gz"
tar xzf ne.tar.gz
install -m755 "node_exporter-${NE_VER}.linux-amd64/node_exporter" /usr/local/bin/node_exporter
rm -rf ne.tar.gz "node_exporter-${NE_VER}.linux-amd64"
mkdir -p /var/lib/node_exporter/textfile
chown -R node_exporter:node_exporter /var/lib/node_exporter

echo "### 5. textfile-метрики туннеля"
cat > /usr/local/bin/aitunnel_metrics.sh <<'EOF'
#!/usr/bin/env bash
# Пишет prom-метрики здоровья туннеля для node_exporter textfile collector.
OUT=/var/lib/node_exporter/textfile/aitunnel.prom
TMP="$(mktemp "${OUT}.XXXX")"
active=$(systemctl is-active sing-box >/dev/null 2>&1 && echo 1 || echo 0)
listening=$(ss -lun 2>/dev/null | grep -q ':45821' && echo 1 || echo 0)
if command -v conntrack >/dev/null 2>&1; then
  peers=$(conntrack -L -p udp --dport 45821 2>/dev/null | grep -oE 'src=[0-9.]+' | sort -u | wc -l)
else
  peers=0
fi
{
  echo '# HELP aitunnel_service_active sing-box systemd active (1=up,0=down)'
  echo '# TYPE aitunnel_service_active gauge'
  echo "aitunnel_service_active ${active}"
  echo '# HELP aitunnel_port_listening UDP 45821 listening (1=yes,0=no)'
  echo '# TYPE aitunnel_port_listening gauge'
  echo "aitunnel_port_listening ${listening}"
  echo '# HELP aitunnel_active_peers unique remote peers on tunnel port (last conntrack window)'
  echo '# TYPE aitunnel_active_peers gauge'
  echo "aitunnel_active_peers ${peers}"
} > "$TMP"
chmod 644 "$TMP"
mv "$TMP" "$OUT"
EOF
chmod +x /usr/local/bin/aitunnel_metrics.sh

echo "### 6. systemd units"
cat > /etc/systemd/system/node_exporter.service <<'EOF'
[Unit]
Description=Prometheus Node Exporter
After=network.target

[Service]
User=node_exporter
ExecStart=/usr/local/bin/node_exporter \
  --web.listen-address=127.0.0.1:9100 \
  --collector.textfile.directory=/var/lib/node_exporter/textfile
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/aitunnel-metrics.service <<'EOF'
[Unit]
Description=AI tunnel textfile metrics

[Service]
Type=oneshot
ExecStart=/usr/local/bin/aitunnel_metrics.sh
EOF

cat > /etc/systemd/system/aitunnel-metrics.timer <<'EOF'
[Unit]
Description=Run AI tunnel metrics every 30s

[Timer]
OnBootSec=30
OnUnitActiveSec=30
AccuracySec=5s

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now node_exporter.service
systemctl enable --now aitunnel-metrics.timer
systemctl start aitunnel-metrics.service

echo "### DONE — проверка"
echo "swap:"; swapon --show
echo "сервисы:"; systemctl is-active node_exporter sing-box aitunnel-metrics.timer
echo "tunnel-метрики:"; curl -s localhost:9100/metrics | grep '^aitunnel'
echo "node_exporter отвечает (строк метрик): $(curl -s localhost:9100/metrics | wc -l)"
