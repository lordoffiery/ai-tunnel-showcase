# AI Tunnel — инфраструктура

Личный туннель для доступа к AI-сервисам (и заблокированному) из РФ.
Документ для поддержки: топология, серверы, как чинить.

## Топология (актуальная, 2026-06-27)

```
клиент (Mac / Windows / iPhone)
   │  Hysteria2 / UDP :45821  (внутри РФ — ТСПУ пропускает)
   ▼
РУ-relay  ENTRY_SERVER_IP  (Yandex Cloud, ru-central1-a)
   │  Hysteria2 / UDP :45821  (ДЦ↔ДЦ, ~18ms YC→Helsinki)
   ▼
EU-выход  EXIT_SERVER_IP  (Hetzner, Helsinki)
   │  direct
   ▼
интернет (AI / соцсети / etc), выход loc=FI
```

e2e через туннель ≈ я→YC (~5ms) + YC→Helsinki (~18ms) ≈ **~24ms** (быстрее прямого
задушенного захода в Helsinki ~30ms — relay реально выигрывает).

**Старое (остановлено 2026-06-27, по латентности перешли на YC+Helsinki):** RuVDS
M9 `OLD_RU_SERVER_IP` (вход) и UltaHost Франкфурт `OLD_DE_SERVER_IP` (выход) — sing-box +
мониторинг `systemctl disable --now`. VM не удалены (на случай отката), но из прода выведены.

## Два режима выхода (на РУ)

РУ-сервер слушает **два порта**, выбор порта = выбор точки выхода:

| Порт | Маршрут | Выход | Когда |
|---|---|---|---|
| `:45821` (`cli-in`) | YC → Helsinki | Финляндия (`EXIT_SERVER_IP`) | заграничный выход (AI и т.п.) |
| `:45822` (`cli-ru-exit`) | YC → direct | **Россия** (`ENTRY_SERVER_IP`, YC) | стабильная прокся: когда провайдер «шалит» с пингом до заграницы — ходишь через РФ-IP YC |

- Клиент DE-выход: `singbox-profile.json` (gateway → :45821), режимы Off/AI/Full
- Клиент РУ-выход: `singbox-ruexit.json` (gateway → :45822, весь трафик включая .ru через РУ)
- **Windows:** трей-режим **RU-exit** (отдельная задача `AiTunnelRuExit` + конфиг ruexit; переключение перезапускает sing-box, т.к. это другой конфиг, не селектор). После `git pull` нужно **переустановить** (`Install AI Tunnel.cmd`), чтобы зарегистрировалась задача `AiTunnelRuExit` и обновился трей.

**Зачем relay:** мобильные операторы РФ режут любой туннель «клиент → заграница»
(прямой UDP, Reality/TLS, CDN/Cloudflare, ECH, XHTTP, QUIC — всё проверено, всё резалось:
forward доходит, обратный путь душится; UDP к загранице зарезан целиком).
Relay уводит самый жёсткий участок (клиент↔сервер) **внутрь РФ**, где ТСПУ мягкий,
а трудный трансграничный хоп выполняется между дата-центрами (ДЦ-аплинк чище мобильного).
Подтверждено: с мобильного `212.233.x` через relay → `loc=DE`.

## Серверы

| Роль | IP | Провайдер / ДЦ | Доступ | Что крутится |
|---|---|---|---|---|
| **РУ-relay (вход)** | ENTRY_SERVER_IP | Yandex Cloud, ru-central1-a, Ubuntu 22.04, 2CPU/2GB | SSH-ключ `~/.ssh/id_ed25519` (`yc-user`, sudo) | sing-box: hysteria2 inbound :45821 → outbound к Helsinki + :45822 → direct (РФ-выход). Мониторинг: Prometheus+Grafana (`:3000`)+node/blackbox/mtr |
| **EU-выход** | EXIT_SERVER_IP | Hetzner, Helsinki | SSH-ключ `~/.ssh/id_ed25519` (root) | sing-box: hysteria2 inbound :45821 → direct. node_exporter+blackbox+mtr (скрейп через autossh YC→Helsinki) |
| ~~DE-выход~~ | ~~OLD_DE_SERVER_IP~~ | UltaHost, Франкфурт | — | **остановлен 2026-06-27** (заменён Helsinki) |
| ~~РУ-relay~~ | ~~OLD_RU_SERVER_IP~~ | RuVDS, M9 Москва | — | **остановлен 2026-06-27** (заменён YC) |

> ⚠️ YC-IP `ENTRY_SERVER_IP` — **эфемерный** (сменится при stop/start VM); для постоянства резервировать static-IP. Снести VM: `~/yandex-cloud/bin/yc compute instance delete ai-tunnel-relay-yc`.
> Доступ к серверам — **по SSH-ключу**. Root/cloud-пароли — в панелях провайдеров, в репо не хранятся. Grafana-пароль YC — в env `grafana-server` (`GF_SECURITY_ADMIN_PASSWORD`), не в репо.

## Сетевой тюнинг хостов sing-box (важно для качества)

Файл `relay/99-aitunnel-sysctl.conf` → `/etc/sysctl.d/` на **обоих** хостах (вход и выход).
**Урок 2026-06-27:** hysteria2/quic-go не поднимает UDP-буфер сам — дефолт сокета берётся из
`net.core.rmem_default`. Поднимать только `rmem_max` бесполезно (сокет остаётся 208КБ → под
нагрузкой ~30 дропов/с, `node_netstat_Udp_RcvbufErrors` растёт). Решает `rmem_default=8M`.
Проверка: `sudo ss -uanm | grep -A1 :45821 | grep skmem` → `rb8388608`, `d0`. Под 6.75 Гбит/с — 0 дропов.
После правки sysctl — **перезапустить sing-box** (сокеты пересоздаются с новым буфером).

## Конфиги в этом репо

| Файл | Что |
|---|---|
| `singbox-profile.json` | клиент Windows (sing-box 1.13). gateway = Hysteria2 → вход YC. Селекторы ai/rest, route с AI/соцсети-доменами |
| `mac-app-profile.json` | клиент macOS (официальный SFM). Те же селекторы/маршрутизация |
| `iphone-profile.json` | клиент iPhone (официальный sing-box из TestFlight). Простой full-tunnel |
| `mom-profile.json` | легаси-конфиг под sing-box VT 1.11 (мамин телефон) |
| `singbox-ruexit.json` | RU-exit: весь трафик через РФ-IP YC (`:45822`) |
| `relay/ru-config.json` | серверный конфиг входа YC (`/etc/sing-box/config.json` на `ENTRY_SERVER_IP`); outbound `de` → Helsinki `EXIT_SERVER_IP` |
| `relay/99-aitunnel-sysctl.conf` | сетевой тюнинг (UDP-буферы и т.п.) → `/etc/sysctl.d/` на вход+выход |
| `windows/`, `Install/Uninstall AI Tunnel.cmd` | Windows-лаунчер (трей + автозапуск). macOS/iOS — официальные приложения, см. [INSTALL.md](INSTALL.md) |
| `diag-relay.sh` | диагностика цепочки клиент→YC→Helsinki |

## Поддержка / частые операции

**Проверить цепочку** (с любой сети):
```bash
bash ~/ai-tunnel/diag-relay.sh        # пишет ~/ai-tunnel/last-diag.log
```
Ожидаемо: `IP через relay: EXIT_SERVER_IP`, `loc=FI`.

**Рестарт входа YC** (если отвалился):
```bash
ssh yc-user@ENTRY_SERVER_IP 'sudo systemctl restart sing-box && systemctl is-active sing-box'
```
**Рестарт выхода Helsinki:**
```bash
ssh root@EXIT_SERVER_IP 'systemctl restart sing-box && systemctl is-active sing-box'
```
**Проверить порты:**
```bash
ssh yc-user@ENTRY_SERVER_IP 'ss -ulnp | grep 4582'    # вход YC (45821 + RU-exit 45822)
ssh root@EXIT_SERVER_IP 'ss -ulnp | grep 45821'    # выход Helsinki
```

## Обновление клиентов (после смены конфига)

После правки клиентского `.json` (через `git pull`):
- **Windows:** `git pull` → трей **Stop → Start** (сам трей/Scheduled Tasks не трогать — поменялся только конфиг)
- **macOS:** переимпортировать `mac-app-profile.json` в SFM → переключить тумблер
- **iPhone:** переимпортировать `iphone-profile.json` в официальный sing-box → тумблер OFF/ON (мамин — `mom-profile.json` в sing-box VT)

## Логи (для отладки)

- **`tunnel.log`** (в папке репо) — лог самого sing-box: подключения, handshake, ошибки туннеля. Пишут оба конфига (`output: tunnel.log`).
- **`tray.log`** (Windows, в папке репо) — лог трея: клики режимов, переключения Core↔RU-exit, вывод schtasks/taskkill, ошибки. Смотреть при проблемах с переключением режимов на винде.
- `*.log` в `.gitignore` — в репо не попадают.

## Диагностика

`diag-relay.sh` проверяет всю цепочку клиент→YC→Helsinki (пишет `~/ai-tunnel/last-diag.log`).
Запускать на нужной сети (мобильный/домашний) в обычном терминале — результат в логе.

> Скрипты под провалившиеся векторы (CDN/Reality/XHTTP/ECH/прямой QUIC) убраны из репо; что пробовали и чем кончилось — в разделе «История» выше.

## История (что пробовали, чем кончилось)

- **Hysteria2/UDP прямой к DE** — дома работает, на мобильном UDP к загранице зарезан.
- **Reality/TLS прямой к DE** — обратный путь (ServerHello) режется даже дома.
- **Cloudflare-фронтинг** (VLESS+WS / +ECH / XHTTP) — forward через CF доходит, backward режется на мобильном.
- **QUIC/HTTP3 к Cloudflare** — мобильный режет весь UDP, включая QUIC к CF.
- **✅ Relay через РФ-ДЦ (RuVDS M9)** — РАБОТАЕТ на мобильном. Текущее решение.

## Мониторинг

Стек в `monitoring/` (см. `monitoring/README.md`). Цель — диагностировать, где теряется
трафик: участки **я → YC → Helsinki** + здоровье хостов.

- **YC** `ENTRY_SERVER_IP` (вход): node_exporter + **Prometheus + Grafana `:3000`** (одна на всё),
  blackbox (ICMP YC→Helsinki, YC→1.1.1.1), mtr (YC→Helsinki), alert_logger.
- **Helsinki** `EXIT_SERVER_IP` (выход): node_exporter + blackbox — метрики забираются
  через autossh YC→Helsinki (`fi-tunnel.service`, `:19100`/`:19115`); наружу не публикуются.
- **Клиент** (Mac/Win): `monitoring/client/probe.sh` пингует YC и Helsinki, кладёт `client_*`
  метрики в textfile YC по SSH (LaunchAgent/Scheduled Task раз в 60с). iPhone не покрыт.
- **Дашборды**: `ai-tunnel-yc-path` (стабильность по участкам — главный),
  `ai-tunnel-host` (здоровье хоста, выбор YC/Helsinki через var `instance`).
- Доступ к Grafana: `http://ENTRY_SERVER_IP:3000`, admin / пароль из env (в репо нет).
