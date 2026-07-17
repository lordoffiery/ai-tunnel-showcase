> **Публичная демонстрационная копия.** Это очищенная от секретов версия личного проекта:
> реальные пароли, ключи и IP серверов заменены на плейсхолдеры (`REDACTED_*`, `ENTRY_SERVER_IP`, `EXIT_SERVER_IP`, `example.tld`).
> Репозиторий — чтобы показать архитектуру и то, как всё устроено и настроено; не предназначен для запуска as-is.

# ai-tunnel — личный split-tunnel через свой VPS

Гонит трафик к AI-сервисам (и опционально весь, кроме `.ru/.рф`) через свой VPS.
Движок — [sing-box](https://sing-box.sagernet.org/). Топология: клиент → **вход YC `ENTRY_SERVER_IP:45821`** (Hysteria2, QUIC/**UDP**) → **выход Helsinki `EXIT_SERVER_IP`** → интернет (`loc=FI`). Подробнее — [INFRA.md](INFRA.md).

> 📥 **Установка на устройства (iPhone / macOS / Windows) — см. [INSTALL.md](INSTALL.md).**

> Транспорт — Hysteria2 поверх QUIC/UDP. Перешли с Shadowsocks-2022 (TCP): на душащемся канале TCP-over-TCP схлопывался (`wsarecv timeout` пачками). QUIC несёт TCP юзера поверх UDP и держит троттлинг/потери. TLS самоподписанный (CN=bing.com), клиент ходит с `insecure: true`, поверх — Salamander obfs.

> ⚠️ **PRIVATE-репозиторий.** В конфигах лежат пароль Hysteria2, ключ Salamander и IP серверов — публиковать нельзя.

## Режимы (два селектора `ai` и `rest`)

| Режим | `ai` | `rest` | Что идёт через VPS |
|---|---|---|---|
| **Off** | direct | direct | ничего (всё напрямую, реальный IP) |
| **AI** | gateway | direct | AI-сервисы + соцсети (Twitter/Insta/Telegram/Pornhub/YouTube/rutracker) |
| **Full** | gateway | gateway | всё, кроме `.ru/.рф`/LAN |

Переключаются на лету через Clash API (`127.0.0.1:9090`) или кнопкой в трее (Windows) / вкладке Groups (macOS SFM). На **iPhone** профиль упрощённый — всегда Full, без селектора.

## Файлы

| Файл | Что |
|---|---|
| `singbox-profile.json` | клиент **Windows** (sing-box 1.13): TUN + маршрутизация, селекторы `ai`/`rest`, AI-домены + соцсети + IP-диапазоны Telegram/Meta + ECH-reject для Cloudflare-доменов. |
| `mac-app-profile.json` | клиент **macOS** (официальный SFM): те же селекторы и маршрутизация, без записи лога в файл. |
| `iphone-profile.json` | клиент **iPhone** (официальный sing-box из TestFlight): простой full-tunnel (всё через VPS кроме `.ru`), без селектора. |
| `singbox-ruexit.json` | режим **RU-exit** — весь трафик через РФ-IP YC (`:45822`), когда провайдер шалит с пингом до заграницы. |
| `mom-profile.json` | легаси-конфиг для **sing-box VT** (схема 1.11), full-tunnel — мамин телефон. |
| `relay/ru-config.json` | серверный конфиг **входа YC** (`/etc/sing-box/config.json`): inbound Hysteria2 → outbound на Helsinki + RU-выход. |
| `relay/99-aitunnel-sysctl.conf` | сетевой тюнинг серверов (UDP-буферы) → `/etc/sysctl.d/` на вход+выход. |
| `windows/` + `Install/Uninstall AI Tunnel.cmd` | Windows-лаунчер: трей-переключатель + автозапуск. |
| `diag-relay.sh` | проверка всей цепочки клиент→YC→Helsinki (пишет `~/ai-tunnel/last-diag.log`). |
| `monitoring/` | стек наблюдаемости (Prometheus + Grafana + зонды). См. [monitoring/README.md](monitoring/README.md). |

## Отладка через CLI

Установка — в [INSTALL.md](INSTALL.md); ниже — как гонять ядро напрямую при отладке.

Запустить sing-box с клиентским конфигом (Windows: PowerShell **от администратора**; Mac/Linux: `sudo`):
```
sing-box run -c singbox-profile.json
```
Проверка:
- `https://api.ipify.org` → **реальный** IP (в `direct` обычный трафик идёт напрямую).
- `https://claude.ai/cdn-cgi/trace` → `ip=EXIT_SERVER_IP, loc=FI` (AI через VPS).

Переключение режимов через Clash API (в обычной жизни — кнопкой в трее/Groups):
```
# AI:   ai=gateway, rest=direct     Full: rest=gateway     Off: ai=direct, rest=direct
curl -X PUT http://127.0.0.1:9090/proxies/ai   -d '{"name":"gateway"}'
curl -X PUT http://127.0.0.1:9090/proxies/rest -d '{"name":"gateway"}'
```
> В PowerShell тело JSON — в **одинарных** кавычках (иначе `curl.exe` ломается на `\"`).

Остановка: `Ctrl-C` в окне sing-box — он сам уберёт TUN и маршруты. Лог `warn`; при затыках поднять до `debug` в `log.level` — видно, каким outbound идёт каждое соединение.

> `.ps1`-файлы обвязки — строго ASCII: Windows PowerShell 5.1 читает скрипты как ANSI без BOM, кириллица/тире ломают парсер.
