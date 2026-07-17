# Мониторинг туннеля

Диагностика «где теряется трафик» по участкам **я → YC → Helsinki** + здоровье обоих хостов.
Единый Prometheus + Grafana на **входе YC** (`ENTRY_SERVER_IP`); выход **Helsinki** (`EXIT_SERVER_IP`)
скрейпится через autossh-туннель YC→Helsinki.

## Архитектура

```
клиент (Mac/Win)                 ┌─ YC ENTRY_SERVER_IP (вход) ───────────────────────────────┐
  probe.sh / probe.ps1 ──ssh──┐  │  node_exporter :9100  (job yc-node)                     │
  (я→YC, я→Helsinki ICMP)     ▼  │  blackbox :9115  (ICMP YC→Helsinki, YC→1.1.1.1)         │
                textfile на YC   │  mtr textfile (YC→Helsinki per-hop)                     │
                                 │  alert_logger → /var/log/aitunnel-alerts.log           │
                                 │        └─► Prometheus :9090 ─► Grafana :3000            │
                                 │                    ▲ fi-node :19100 / blackbox :19115   │
                                 └────────────────────│──────────────────────────────────┘
                                    autossh fi-tunnel │ (YC→Helsinki, порты 9100/9115 → 19100/19115)
                                 ┌─ Helsinki EXIT_SERVER_IP (выход) ──────────────────────┐
                                 │  node_exporter :9100 + blackbox :9115 (Helsinki→YC/ext)│
                                 └────────────────────────────────────────────────────────┘
```

- **Один Prometheus** на YC: скрейпит локальный `yc-node` + `fi-node`/`fi-blackbox` через autossh (`fi-tunnel.service`). Helsinki наружу метрики не публикует.
- **Одна Grafana** на YC (`:3000`), единственный datasource `Prometheus` (localhost). Хост выбирается переменной `instance` в дашборде.

## Дашборды (Grafana `ENTRY_SERVER_IP:3000`)

| файл | что |
|---|---|
| `yc/grafana/yc-path-dashboard.json` | **главный**: стабильность по участкам я→YC→Helsinki — loss/RTT/jitter/availability, per-hop mtr, UDP-buffer-errors и throughput обоих хостов |
| `yc/grafana/yc-host-dashboard.json` | здоровье хоста (CPU/RAM/диск/сеть/swap), выбор YC / Helsinki через var `instance` |

## Как читается «где теряется»

- Потери при нормальном RTT + растут `UdpRcvbufErrors`/`InErrors` или CPU в полку → **ресурсы** (тюнинг хоста, см. `relay/99-aitunnel-sysctl.conf` в корне репо).
- Скачки loss/RTT на участке **YC↔Helsinki** при простаивающих хостах → **линк/пиринг** (per-hop mtr; повод искать другой ДЦ).
- Потери только на **я↔YC** (а YC↔Helsinki чисто) → last-mile/ТСПУ оператора, сервером не лечится.
- Клиентские `я→*` в режиме **full** = 0 (ICMP туннель не несёт) → на дашборде фильтр `mode!="full"`.

## Файлы

| | |
|---|---|
| `yc/install-node.sh` | node_exporter + textfile-каталог + swap + journald (ставить на оба хоста) |
| `yc/install-grafana-stack.sh` | Prometheus + Grafana + provisioning (datasource + дашборды) — на YC |
| `yc/prometheus-yc.yml` | scrape-конфиг YC (yc-node + fi-node + blackbox YC/Helsinki) |
| `yc/alerts-yc.yml` | правила алертов (loss/RTT/throughput/UDP-буфер) |
| `yc/blackbox.yml` | конфиг blackbox_exporter (icmp/http модули), на оба хоста |
| `yc/mtr_metrics.sh` | per-hop mtr до цели (аргумент `ip=label`), systemd-timer |
| `yc/alert_logger.sh` | пишет FIRING/RESOLVED в `/var/log/aitunnel-alerts.log` (без пушей) |
| `yc/grafana/*` | provisioning (datasource + dashboards.yaml) + 2 дашборда |
| `client/probe.sh` / `probe.ps1` | клиентский зонд я→YC / я→Helsinki → textfile на YC по SSH |
| `client/com.roman.aitunnel-probe.plist` / `install-probe.cmd` / `run-probe-hidden.vbs` | автозапуск зонда (mac LaunchAgent / Windows Scheduled Task, раз в 60с) |

## Развёртывание (кратко)

Бинари (node_exporter/prometheus/blackbox/mtr) на новый хост копируются с уже работающего (из РФ github таймаутит):
`ssh <живой> 'cat /usr/local/bin/<bin>' | ssh <новый> 'cat > /usr/local/bin/<bin> && chmod 755 ...'`.

```bash
# YC (вход): база + Prometheus + Grafana
scp -r yc/* yc-user@ENTRY_SERVER_IP:/tmp/mon/ && ssh yc-user@ENTRY_SERVER_IP 'sudo bash /tmp/mon/install-node.sh && sudo bash /tmp/mon/install-grafana-stack.sh'
# Helsinki (выход): только node_exporter + blackbox
scp yc/install-node.sh yc/blackbox.yml root@EXIT_SERVER_IP:/tmp/ && ssh root@EXIT_SERVER_IP 'bash /tmp/install-node.sh'
```
blackbox/mtr-timer, autossh `fi-tunnel` (YC→Helsinki) и alert-logger заведены как systemd-юниты на хостах (см. `systemctl cat aitunnel-mtr fi-tunnel aitunnel-alert-logger` на YC).

Клиентский зонд: `client/install-probe.cmd` (Windows) / LaunchAgent из `client/` (mac); ключ клиента → в `authorized_keys` у `yc-user`.

## Заметки

- Grafana открыта на `:3000`, пароль — env `GF_SECURITY_ADMIN_PASSWORD` (`grafana-server` override), в репо нет.
- На 2 GB YC стек Prometheus+Grafana ест ~380 MiB — следить по дашборду «RAM available», есть swap.
- Пуш-уведомления алертов (Telegram) — TODO; пока алерты только в лог на хостах.
