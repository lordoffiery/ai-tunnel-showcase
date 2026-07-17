#!/usr/bin/env bash
# Пишет ПЕРЕХОДЫ алертов Prometheus (firing/resolved) в лог на сервере.
# Без внешней доставки — лог читаем руками: tail /var/log/aitunnel-alerts.log
# Запуск по таймеру (раз в 5 мин) на каждом хосте с локальным Prometheus.
PROM="${1:-http://localhost:9090}"
LOG=/var/log/aitunnel-alerts.log
STATE=/var/lib/aitunnel/alert-state
mkdir -p /var/lib/aitunnel; touch "$STATE"

python3 - "$PROM" "$LOG" "$STATE" <<'PY'
import sys, json, time, urllib.request, os
prom, logp, statep = sys.argv[1], sys.argv[2], sys.argv[3]
now = time.strftime('%Y-%m-%d %H:%M:%S')
try:
    data = json.load(urllib.request.urlopen(prom + "/api/v1/alerts", timeout=10))
    alerts = data["data"]["alerts"]
except Exception as e:
    sys.exit(0)  # Prometheus недоступен — молча выходим

def key(a):
    l = a["labels"]
    rest = ",".join(f"{k}={v}" for k, v in sorted(l.items()) if k not in ("alertname", "severity"))
    return f'{l.get("alertname","?")}' + (f'{{{rest}}}' if rest else "")

firing = {}
for a in alerts:
    if a.get("state") == "firing":
        firing[key(a)] = (a.get("labels", {}).get("severity", "?"),
                          a.get("annotations", {}).get("summary", ""),
                          str(a.get("value", "")))

prev = set()
if os.path.exists(statep):
    prev = set(l.strip() for l in open(statep) if l.strip())

cur = set(firing)
lines = []
for k in sorted(cur - prev):
    sev, summ, val = firing[k]
    lines.append(f"{now} FIRING   [{sev}] {k} value={val} :: {summ}")
for k in sorted(prev - cur):
    lines.append(f"{now} RESOLVED          {k}")

if lines:
    with open(logp, "a") as f:
        f.write("\n".join(lines) + "\n")

with open(statep, "w") as f:
    f.write("\n".join(sorted(cur)))
PY
