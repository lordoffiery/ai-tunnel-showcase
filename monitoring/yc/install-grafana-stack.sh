#!/usr/bin/env bash
# Разворачивает на VPS Prometheus + Grafana поверх уже стоящего node_exporter.
#   - Prometheus: бинарь + systemd, scrape localhost:9100, retention 15d, bind 127.0.0.1:9090
#   - Grafana: apt-репо, bind 0.0.0.0:3000, admin-пароль из env GFPASS, provisioning (datasource+dashboard)
# Идемпотентно. Запуск: GFPASS=... bash install-grafana-stack.sh
# Provisioning-файлы берутся из той же директории, что и скрипт.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PROM_VER="2.55.1"
: "${GFPASS:?нужен GFPASS (пароль admin Grafana) в окружении}"

echo "### 1. Prometheus ${PROM_VER}"
id prometheus >/dev/null 2>&1 || useradd -rs /bin/false prometheus
if [ ! -x /usr/local/bin/prometheus ] || ! /usr/local/bin/prometheus --version 2>&1 | grep -q "${PROM_VER}"; then
  cd /tmp
  curl -fsSL -o prom.tar.gz "https://github.com/prometheus/prometheus/releases/download/v${PROM_VER}/prometheus-${PROM_VER}.linux-amd64.tar.gz"
  tar xzf prom.tar.gz
  install -m755 "prometheus-${PROM_VER}.linux-amd64/prometheus" /usr/local/bin/prometheus
  install -m755 "prometheus-${PROM_VER}.linux-amd64/promtool" /usr/local/bin/promtool
  rm -rf prom.tar.gz "prometheus-${PROM_VER}.linux-amd64"
fi
mkdir -p /etc/prometheus /var/lib/prometheus
cp "${HERE}/prometheus-yc.yml" /etc/prometheus/prometheus.yml
cp "${HERE}/alerts-yc.yml" /etc/prometheus/alerts.yml
chown -R prometheus:prometheus /etc/prometheus /var/lib/prometheus
promtool check config /etc/prometheus/prometheus.yml

cat > /etc/systemd/system/prometheus.service <<'EOF'
[Unit]
Description=Prometheus
After=network.target

[Service]
User=prometheus
ExecStart=/usr/local/bin/prometheus \
  --config.file=/etc/prometheus/prometheus.yml \
  --storage.tsdb.path=/var/lib/prometheus \
  --storage.tsdb.retention.time=15d \
  --web.listen-address=127.0.0.1:9090
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

echo "### 2. Grafana (apt-репо)"
if ! command -v grafana-server >/dev/null 2>&1 && ! dpkg -l grafana >/dev/null 2>&1; then
  apt-get install -y -qq apt-transport-https software-properties-common wget gpg >/dev/null
  mkdir -p /etc/apt/keyrings
  wget -q -O - https://apt.grafana.com/gpg.key | gpg --dearmor > /etc/apt/keyrings/grafana.gpg
  echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" > /etc/apt/sources.list.d/grafana.list
  apt-get update -qq
  apt-get install -y -qq grafana
fi

echo "### 3. Grafana provisioning + пароль + bind 0.0.0.0"
mkdir -p /etc/grafana/provisioning/datasources /etc/grafana/provisioning/dashboards /var/lib/grafana/dashboards
cp "${HERE}/grafana/datasource.yaml"  /etc/grafana/provisioning/datasources/prometheus.yaml
cp "${HERE}/grafana/dashboards.yaml"  /etc/grafana/provisioning/dashboards/yc.yaml
cp "${HERE}/grafana/"*-dashboard.json /var/lib/grafana/dashboards/
chown -R grafana:grafana /var/lib/grafana/dashboards

mkdir -p /etc/systemd/system/grafana-server.service.d
cat > /etc/systemd/system/grafana-server.service.d/override.conf <<EOF
[Service]
Environment=GF_SECURITY_ADMIN_USER=admin
Environment=GF_SECURITY_ADMIN_PASSWORD=${GFPASS}
Environment=GF_SERVER_HTTP_ADDR=0.0.0.0
Environment=GF_SERVER_HTTP_PORT=3000
Environment=GF_ANALYTICS_REPORTING_ENABLED=false
Environment=GF_ANALYTICS_CHECK_FOR_UPDATES=false
EOF

echo "### 4. Запуск"
systemctl daemon-reload
systemctl enable --now prometheus.service
systemctl restart grafana-server
systemctl enable grafana-server >/dev/null 2>&1 || true

echo "### DONE — проверка (даём сервисам 8с подняться)"
sleep 8
echo "сервисы:"; systemctl is-active node_exporter prometheus grafana-server sing-box
echo "prometheus target up:"; curl -s 'http://localhost:9090/api/v1/query?query=up{job="vps"}' | grep -o '"value":\[[^]]*\]' || true
echo "grafana отвечает:"; curl -s -o /dev/null -w "  http %{http_code}\n" http://localhost:3000/api/health
echo "grafana health:"; curl -s http://localhost:3000/api/health
