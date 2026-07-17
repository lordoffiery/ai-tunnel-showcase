# Роутер — GL.iNet Flint 2 (GL-MT6000)

> **СТАТУС: РАБОТАЕТ на железе (2026-07-15).** OpenWrt 25.12.5 (ванильный, прошит sysupgrade),
> sing-box 1.12.17 из **apk** (homeproxy в репо 25.12 НЕТ — ставим sing-box напрямую).
> Прозрачный туннель для LAN-клиентов подтверждён: claude.ai → `EXIT_SERVER_IP` (colo=HEL, loc=FI),
> обычный трафик → direct. **Plex — играет** (Windows-клиент и Apple TV, Direct Play).
>
> **Ключевое для роутерного TUN (отличия от клиентского конфига):** `auto_redirect: true`
> (nftables-перехват forward-трафика LAN — без него клиенты не идут в туннель), `strict_route: false`
> (со `strict_route:true` ломается dnsmasq → «Network unreachable»), `stack: system`. В UCI
> `/etc/config/sing-box`: `option user 'root'` (для TUN нужен root, дефолт был `sing-box`) + `enabled 1`.
> Установка: `apk add sing-box kmod-tun`, конфиг → `/etc/sing-box/config.json`, `/etc/init.d/sing-box enable`.

Цель: туннель на роутере, чтобы телефоны/телик/гости работали **автоматически без приложений**,
с политиками per-device. Через VPS идёт только **обход + YouTube/стриминг + AI**, остальное direct.

## Маршрутизация — per-device (реализовано на железе)

**Дефолт = Full** (`final: gateway`): всё через туннель, кроме `.ru/.рф/.xn--p1ai` и приватного LAN.
Исключения — по **source-IP клиента** (IP закреплены DHCP-резервацией по MAC в `/etc/config/dhcp`):

| Устройство | IP | Режим |
|---|---|---|
| Корп-мак | `192.168.1.10` | **direct** — весь трафик мимо туннеля (правило ДО AI-доменов; корп-VPN рулит сам) |
| Винда | `192.168.1.241` | **AI** — AI/заблок → туннель, остальное direct (правило ПОСЛЕ AI-доменов) |
| iPhone / ТВ / гости | dhcp | **Full** (дефолт) |

Общие правила (для всех): `.ru` + приватный LAN → direct; AI/YouTube/стриминг/Telegram/Meta/Twitter → gateway.
Порядок `route.rules`: `sniff` → `hijack-dns` → `private→direct` → `.ru→direct` → **`corpmac(.10)→direct`** →
`AI-домены→gw` → `tg/meta-ip→gw` → **`winda(.241)→direct`** → `final=gateway`. Порядок важен: source-правило
корп-мака стоит ДО доменных (весь его трафик direct), винды — ПОСЛЕ (AI уже ушёл в gw, остальное direct).

Транспорт — Hysteria2 + Salamander → вход YC `ENTRY_SERVER_IP`. Windows-клиент (трей) в Full = оверрайд роутера
(перехватывает трафик винды раньше, роутер пропускает к YC direct — двойного туннеля нет).

## ✅ Гарантия для Plex / DLNA / локальной сети

Локальный медиатрафик **никогда не уходит в туннель** — правило `ip_is_private → direct` стоит
ПЕРВЫМ среди маршрутных (до `final: gateway`), поэтому LAN всегда direct независимо от режима. Plex-сервер ↔
клиенты, DLNA-обнаружение (SSDP `1900/udp`, Plex GDM `32410–32414/udp`) и потоки остаются
локальными на полной скорости LAN.

**Условия, чтобы DLNA/Plex видели друг друга (мультикаст):**
- медиасервер и клиенты — в **одной подсети / одном SSID**, без **AP-isolation** и не в гостевой сети;
- per-device политики делать **policy-routing по IP/MAC на одной подсети** (не VLAN'ами) — тогда
  мультикаст ходит из коробки;
- если позже сегментируем по VLAN — понадобится рефлектор обнаружения (igmpproxy/udpxy для SSDP
  или avahi для mDNS).

## План настройки (когда приедет)

1. Перепрошить на актуальную **глобальную** прошивку с gl-inet.com.
2. Установить sing-box/homeproxy; импортировать outbound+route из `flint2-singbox.json`
   (homeproxy проставит свой TUN: **system-стек** + `auto_redirect` для транспарент-проксирования
   LAN-клиентов — на маке эти поля не валидируются, поэтому в draft их нет).
3. Проверить, что LAN/Plex-подсеть в direct (правило `ip_is_private`), медиасервер и ТВ — в одной сети.
4. Per-device политики по IP/MAC (телик → стриминг+YouTube, телефоны → обход/AI, гости/IoT → direct).
5. Автоприменение по подключению к WiFi.

## Flint 2 — прошивка и офлоад (заметки из [большого треда](https://forum.openwrt.org/t/gl-inet-flint-2-gl-mt6000-discussions/173524))

- **Полная mainline-поддержка OpenWrt** (target `mediatek/filogic`, профиль `glinet_gl-mt6000`,
  `aarch64_cortex-a53`). Можно ставить **ванильный OpenWrt** вместо стоковой GL-прошивки — удобнее
  для opkg/homeproxy/sing-box/Plex. GL-прошивка тоже OpenWrt (23.05-based) — если нужен GL-UI.
- **Ставить стабильный релиз** (`25.12.x` или `24.10.x` — юзеры зовут «excellent/stable»), **не
  SNAPSHOT** (bleeding kernel — у части ребуты/DHCP-глюки). Апгрейды через `owut`.
- **Включить WED** (Wireless Ethernet Dispatch, HW-офлоад) — держит гигабит на direct/LAN/Plex; пакет
  `bridger` офлоадит и WLAN↔WLAN. Совместимо с SQM на WAN/PPPoE.
- **Throughput туннеля — реальность:** WireGuard на MT7986 ~900 Мбит/с (kernel-крипта), НО наш
  **Hysteria2/QUIC — userspace, CPU-bound ~300–400 Мбит/с**; WED его **не** ускоряет (офлоадит только
  не-туннельный путь). Итог: direct/LAN/Plex — гигабит, туннель — сотни Мбит/с (хватает под стриминг).
- **1 ГБ RAM — главный лимит** для «Plex + туннель разом» (у грядущего Flint 4 будет 2 ГБ) → Plex
  держать нативным/лёгким. ~10 Вт, термопроблем нет.
- Референсы: [OpenWrt Wiki GL-MT6000](https://openwrt.org/toh/gl.inet/gl-mt6000), community «Pesa's build»
  (оптимизированный, с bridger).

## Файлы

| | |
|---|---|
| `flint2-singbox.json` | DRAFT клиентского конфига роутера: фиксированный роутинг, LAN/`.ru` → direct, обход/стриминг/AI → gateway |

## Плекс-сервер на самом роутере — да, но только Direct Play

Пакет под OpenWRT есть: [`jkool702/openwrt-plexmediaserver`](https://github.com/jkool702/openwrt-plexmediaserver).
Берёт официальный ASUSTOR ARMv8-билд Plex, распаковывает на USB-диск, делает xz-squashfs образ и
монтирует его в RAM (~100–120 МБ, ~10–12% от 1 ГБ). Протестирован на dynalink dl-wrx36
(quad Cortex-A53 @2.2ГГц + 1ГБ + USB3) — **тот же класс железа, что Flint 2**, так что заведётся.

**Нужно:** USB3 + внешний диск под библиотеку; opkg-пакеты `squashfs-tools-mksquashfs
kmod-fs-squashfs kmod-usb-core kmod-usb-storage` (+ драйвер ФС диска); GL-прошивка с работающим opkg.

**Хранилище (для Plex; туннелю диск НЕ нужен — он живёт на eMMC):**
- **USB3 SSD оптимально** — bus-powered (без отдельного БП, в отличие от 3.5″ HDD), тихий, а быстрый
  рандом-I/O ускоряет метабазу Plex и сканирование библиотеки. 2.5″ SATA-SSD в USB3-боксе или портативный
  USB-SSD (проверенный вариант — **Samsung T7 / T7 Shield 1–2 ТБ**; Gen2-диск в USB3.0-порт роутера
  договорится на USB3.0 — для Direct Play с запасом). На OpenWrt поставить `kmod-usb-storage-uas` (UAS).
- HDD потянет сам стриминг (Direct Play = последовательное чтение), но 3.5″ нужен свой БП, 2.5″ — на грани по питанию.
- **Формат ext4** (не NTFS — `ntfs-3g` грузит тот же A53, что и туннель). Объём — по медиатеке + метабаза (растёт до неск. ГБ).

**Ограничение (главное):** A53 **не тянет видео-транскодинг** — всё ≥720p с транскодом заикается.
Решение: в настройках Plex **выключить видео-транскод, играть Direct Play** (клиент сам понимает
кодек). Аудио-транскод — ок (автор гонял 4K HDR HEVC на Apple TV с аудио-транскодом, 0 дропов).

**С нашим туннелем:** Plex ест ~120 МБ и при Direct Play почти не грузит CPU (просто отдаёт файлы),
а туннель — CPU-bound. На 1 ГБ / quad-A53 уживутся при Direct Play + умеренном туннеле; под тяжёлой
одновременной нагрузкой (высокий трафик туннеля + стримы) будут конкурировать. LAN-стриминг Plex
всё равно `direct` (`ip_is_private`), туннель его не трогает.

**Два способа поставить Plex на роутер:**
- **Нативно (jkool702, рекомендую для Flint 2)** — RAM-squashfs, ~120 МБ, легче по памяти. Лучше
  для 1 ГБ-роутера, где рядом крутится туннель.
- **Docker** (`linuxserver/plex`, [гайд Seeed](https://wiki.seeedstudio.com/OpenWrt-Plex-Media-Server-on-Docker/))
  — удобнее в управлении (LuCI Docker UI, автообновление), но `dockerd`+`containerd`+контейнер
  тяжелее; на 1 ГБ рядом с туннелем впритык. В гайде Seeed показан на **x86 ODYSSEY (J4125)** / Pi CM4 —
  мощнее Flint 2. **Транскодинг Docker не добавляет** — SoC всё тот же ARM без HW-транскода.

**Практика (из [треда OpenWrt-форума](https://forum.openwrt.org/t/plex-media-server-for-openwrt/179676)):**
- Пакеты: `opkg update && opkg install unzip curl squashfs-tools-mksquashfs` (+ usb/fs kmods выше).
- **Почему нативно, а не Docker:** squashfs-образ ~76 МБ запускается **из RAM** (tmpfs); Docker-образ
  ~350 МБ живёт на USB-диске и крутится с него → заметно медленнее (автор: PMS «с диска» на роутере
  «практически неюзабелен»). На квад-A53 нативно — низкая нагрузка (подтверждено даже на dual-A53).
- **Авто-рестарт через `monit`** (PMS изредка падает): `opkg install monit`, контрол-файл проверяет
  pidfile + порт `32400` + `/web` → рестарт сервиса. Ставить для set-and-forget.
- **Ловушка PGS-субтитров:** графические PGS-сабы (частые в Blu-ray-ремуксах) заставляют сервер
  **транскодить даже при Direct Play** — часть клиентов их не рисует, а Plex (closed source) транскод
  полностью не отключает. Решение: **SRT**-сабы (текстовые) или качать сабы прямо в клиенте Plex.
- Путь библиотеки настраивается через UCI (`plex_browser_root` / `plex_drive_dev` / `plex_drive_mnt`)
  — можно extroot / кастомный маунт / примонтированный rclone-remote.
- «`uci: Entry not found`» при первом запуске — доброкачественные варнинги, установка проходит.

### ⚠️ ГЛАВНАЯ ГРАБЛЯ: Plex-сервер НЕ должен ходить в plex.tv через туннель

**Симптом:** воспроизведение падает с `s1001` / «не удалось создать сессию воспроизведения».
Файлы **из папки** (Direct file) при этом играют, а нормальный play через клиент — нет. В браузере
интерфейс открывается, метаданные с токеном отдаются (`200`), стрим по прямой ссылке идёт (`206`) —
но `.../video/:/transcode/universal/decision` возвращает `400`.

**Причина:** роутер по дефолту заворачивает **весь** трафик в туннель (`final: gateway`), включая
служебные запросы Plex-сервера к `plex.tv`. С финского exit-IP `plex.tv` **не признаёт сервер твоим**
(owner-авторизация ломается) → `.../api/v2/user`, `features`, `prefs` отдают `403`, а модуль decision
дёргает свой же `127.0.0.1:32400/library/metadata` **без токена**, рассчитывая на owner-доверие, и
получает `401 → 400 → s1001`. Сам медиапоток тут ни при чём — он всегда `direct` (LAN, `ip_is_private`);
в туннель случайно уходил только **control-plane** к plex.tv.

**Фикс** — в `route.rules` (после `.ru → direct`) добавить:
```json
{ "domain_suffix": ["plex.tv", "plexapp.com", "plex.direct", "plex.services"], "outbound": "direct" }
```
После этого сервер общается с plex.tv с реального RU-IP, owner-статус восстанавливается
(`features`/`prefs` → `200`), decision снова доверяет localhost → play едет. Нужен **рестарт Plex**,
чтобы owner-статус устоялся. Проверено: заиграло и на Windows-клиенте, и на Apple TV.

Мораль: **любой self-hosted сервис с облачной owner-привязкой (Plex и подобные) на роутере с
full-tunnel-дефолтом надо явно уводить в `direct` по домену его control-plane** — иначе облако видит
чужой гео-IP и рвёт доверие, а симптом выглядит как «сетевая ошибка воспроизведения».

**Итог:** как all-in-one под Direct Play на Flint 2 — рабочий вариант (нативный jkool702).
**Нужен транскодинг или много потоков** — брать **x86-мини-ПК с Intel QuickSync** (там Docker
`linuxserver/plex` + аппаратный транскод = полноценный Plex), а роутер оставить только на
туннель+маршрутизацию. Промежуточный лёгкий вариант — `minidlna` (пакет OpenWRT) для простой
раздачи файлов с USB без плексовых фич.

## Transmission — торрент-клиент со split-роутингом (реализовано на железе, 2026-07-16)

`transmission-daemon 4.1.2` из apk (`apk add transmission-daemon transmission-web luci-app-transmission`),
конфиг через UCI `/etc/config/transmission` (`config_overwrite=1` → settings.json генерится из UCI).

**Ключевые настройки (UCI):** `enabled=1`, `user/group=root`, `config_dir=/mnt/ssd/.transmission`
(на SSD, иначе дефолт `/tmp` = RAM и слетает при ребуте), `download_dir=/mnt/ssd/downloads`,
`incomplete_dir=/mnt/ssd/downloads/.incomplete` (`incomplete_dir_enabled=true`), RPC на `:9091`
(`rpc_whitelist_enabled=true`, `rpc_whitelist=127.0.0.1,192.168.1.*`, `rpc_host_whitelist_enabled=false`
— иначе Transmission 4 отдаёт `403 unrecognized host`). Веб: **http://192.168.1.1:9091/transmission/web/**.
Autostart: `/etc/init.d/transmission enable`.

### Split-роутинг: трекеры через туннель, пиры мимо (главное)

Задача: **сами трекер-сайты (заблокированы в РФ) → через туннель**, а **скачивание/пиры → direct**
(не грузить туннель bulk-трафиком, торренты прятать не нужно). Реализовано в `flint2-singbox.json`:

1. **Трекер-домены → gateway** — добавлены в общий gateway-domain-блок: `rutracker.org`/`t-ru.org`/
   `rutrk.org`, `nnmclub.to`/`nnm-club.me`/`nnm-club.name`, `kinozal.tv`/`kinozal.me`/`kinozal.guru`,
   `rutor.info`/`rutor.org`/`rutor.is`/`rutor.gg`/`new-rutor.org`. Анонс/scrape по HTTPS → sing-box
   снифает SNI → правило домена → туннель.
2. **Пиры → direct** — правило `{ "process_name": ["transmission-daemon"], "outbound": "direct" }`,
   стоит **ПОСЛЕ** gateway-domain-правила и ip-cidr, но до `final`. Логика порядка: анонс к трекеру
   ловит domain-правило (выше) → gateway; пир-соединения домена не имеют → падают на process-правило
   → direct.

**Проверено (info-лог sing-box + тестовый магнит):** 16 пиров, 2.17 МБ/с, **487 соединений direct,
0 gateway** — все пир-IP ушли мимо туннеля. `process_name`-матчинг router-локального процесса при
`stack:system`+`auto_route` работает (basename из `/proc/pid/exe`).

**Порядок route.rules с Transmission:** `sniff` → `hijack-dns` → `private→direct` → `.ru→direct` →
`plex.tv→direct` → `corpmac(.10)→direct` → `AI+трекеры→gateway` → `meta-ip→gateway` →
**`process transmission-daemon→direct`** → `winda(.241)→direct` → `final=gateway`.

**Опционально (не сделано):** входящий peer-port `51413` на WAN не проброшен — на скачивание не влияет
(исходящие пир-соединения работают, что и подтвердил тест); проброс улучшил бы connectable/сид, но
требует WAN→router:51413 accept-правило на публичном PPPoE-IP.

### ⚠️ ГРАБЛЯ: config_dir нужны подпапки `torrents/`+`resume/`, иначе торренты не переживают ребут

**Симптом:** после перезагрузки роутера активные торренты исчезают из списка, `.part`-файлы
осиротевают. При этом `config_dir` содержит только `settings.json`, а `torrents/`/`resume/` пусты
даже во время работы.

**Причина:** transmission на OpenWrt запускается в **procd-ujail** (песочница), которая bind-mount'ит
внутрь только **уже существующие** пути из своих `-w` флагов. Свежий `config_dir` содержит лишь
`settings.json` — подпапок `torrents/`/`resume/`/`blocklists/` нет на диске → ujail не может их
пробросить → transmission внутри песочницы не может их создать → `.torrent`/`.resume` **никуда не
пишутся**. Флаг `net.core` тут ни при чём; `sendto: Network unreachable` в логе при старте — отдельный
транзиент (DHT дёргается до поднятия сети на буте).

**Фикс (одноразовый, персист на SSD):**
```sh
mkdir -p /mnt/ssd/.transmission/torrents /mnt/ssd/.transmission/resume /mnt/ssd/.transmission/blocklists
chmod 777 /mnt/ssd/.transmission/torrents /mnt/ssd/.transmission/resume /mnt/ssd/.transmission/blocklists
/etc/init.d/transmission restart
```
После этого `.torrent` пишется при добавлении торрента, `resume` — при штатной остановке (procd stop
на ребуте = штатная), оба переживают перезагрузку. Проверено стоп/стартом: торрент возвращается на
своём прогрессе.

### ⚠️ ГРАБЛЯ: download-dir обязан быть ВНУТРИ jailed-ветки (иначе ENOSPC на пустом диске)

**Симптом:** торрент качается до 100%, но финальное перемещение падает
`Couldn't move '.../.incomplete' to '/mnt/ssd/media/Movies': No space left on device (28)`
— при сотнях ГБ свободного места.

**Причина:** та же ujail-природа, что и с `resume/`. procd-ujail пробрасывает внутрь песочницы
только пути из UCI (`download_dir` + `incomplete_dir` + `config_dir`). Если задать торренту
**download-dir вне** этих путей (например per-torrent `/mnt/ssd/media/Movies`, когда UCI
`download_dir=/mnt/ssd/downloads`), то внутри jail такого пути нет → transmission создаёт его в
**tmpfs-корне песочницы** (RAM, ~несколько МБ) → перемещение 12 ГБ падает в ENOSPC. Место на
реальном диске ни при чём.

**Фикс:** держать все целевые папки под одной jailed-веткой. У нас: `download_dir=/mnt/ssd/media`
(джейлит всю ветку), `incomplete_dir=/mnt/ssd/media/.incomplete` (та же ветка → перемещение =
быстрый rename, без копирования; Plex игнорит dot-папку). Per-torrent download-dir тогда — только
подпапки `/mnt/ssd/media/Movies` / `/mnt/ssd/media/TV`, все внутри jail. Правило: **любой
download-dir, задаваемый торренту, должен лежать под UCI `download_dir`** (иначе вне песочницы).

### Холодный ребут — что выживает (проверено 2026-07-16)

Полностью переживают перезагрузку: sing-box (правила plex.tv/split-роутинг/per-device, `/etc` = flash),
transmission-настройки + лимит раздачи (UCI), SSD-монтирование (`/etc/config/fstab` по UUID), PPPoE-WAN
(IP эфемерный — меняется), Wi-Fi `Home_110`, автозапуск всех сервисов (`S99` sing-box/transmission/plex,
`S60` monit), Plex-данные (`/mnt/ssd`), monit-сторож. Единственное, что терялось — торренты (грабля
выше), теперь пофикшено.

## GeoIP-RU: RU-сервисы в direct без списка доменов

Проблема: full-tunnel гонит всё **не-`.ru`** в туннель, ломая российские сервисы на `.com/.net`
(2GIS `2gis.com`, Яндекс.Карты `*.yandex.net`, каршеринг, банки → на их RU-сервер прилетает финский
IP → сервис режет/пустой). Держать список таких доменов — догонялки.

Решение — **маршрут по стране IP назначения**: российский IP → `direct`, иначе → туннель. Одним
правилом ловится любой RU-хостинг независимо от TLD; заблокированное (Twitter/YouTube — иностранные IP)
в geoip-ru не попадает → идёт в туннель как надо.

```json
"route": {
  "rule_set": [
    { "tag": "geoip-ru", "type": "local", "format": "binary", "path": "/etc/sing-box/geoip-ru.srs" }
  ],
  "rules": [
    ... sniff / hijack-dns / ip_is_private / .ru→direct / plex.tv→direct ...
    { "rule_set": "geoip-ru", "outbound": "direct" },   // после .ru/plex, ДО AI-gateway
    ...
  ]
}
```

Файл базы кладём **локально** на роутер (не remote-URL — чтобы не зависеть от скачивания на буте):
```sh
curl -fsSL -o /etc/sing-box/geoip-ru.srs \
  https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/geoip-ru.srs
```
(качается через туннель роутера; ~50 КБ, ~10800 RU-диапазонов; обновлять раз в неск. месяцев).
Оговорка: RU-сервис на **иностранном CDN** (Cloudflare/AWS) geoip-ru не поймает — на такие оставить
точечный domain-direct. Проверка: `sing-box rule-set decompile /etc/sing-box/geoip-ru.srs` покажет
диапазоны; в debug-логе матч виден как `router: match[N] rule_set=geoip-ru => route(direct)`.

## Reject QUIC — приложения с Cronet/Chromium-стеком

**Симптом:** приложение (напр. Ozon) не открывается через домашний Wi-Fi, а веб-версия того же
сервиса в браузере — работает; на мобильном интернете аппка тоже работает. Причина: приложения на
Chromium/Cronet-стеке агрессивно гонят **QUIC (HTTP/3, UDP)** и плохо откатываются на TCP; QUIC через
прозрачный перехват sing-box стопорится, а браузер (Safari) спокойно падает на TCP → веб живёт, аппка
нет. В debug-логе видно `sniffed packet protocol: quic, client: chromium`.

**Фикс:** глобально резать QUIC → всё уходит на TCP/HTTP2 (который работает):
```json
{ "protocol": "quic", "action": "reject" }   // после ip_is_private, до маршрутных правил
```
Туннель это НЕ ломает (hy2 к YC — собственный транспорт outbound, не под `route.rules`). YouTube и
прочее просто используют TCP вместо HTTP/3 (функционально идентично, чуть менее эффективно). Это
стандартная практика для прозрачных прокси (QUIC ещё и прячет SNI, мешая доменной маршрутизации).

**Порядок правил (важно):** `geoip-ru → direct` должен стоять **ПОСЛЕ** правил заблокированного
(`AI-домены → gateway`), иначе блок-сайт, отрезолвившийся на российский IP (CDN с RU-PoP, YouTube GGC),
уйдёт мимо туннеля и будет недоступен. Итоговый порядок: sniff → hijack-dns → private→direct →
**quic→reject** → .ru→direct → plex→direct → колонка(.217)→direct → **AI-домены→gateway** → meta-ip→gateway →
**geoip-ru→direct** → transmission→direct → винда+корп-мак(.241,.10)→direct → final=gateway.

## Прямой PPPoE + авто-восстановление (без второго роутера)

WAN — **прямой PPPoE** к провайдеру (двойного NAT нет, старый роутер убран). UCI `network.wan`:
`proto='pppoe'`, `device='eth1'`, `username`/`password` (в git НЕ кладём — секрет), `ipv6='auto'`,
плюс два ключа для отказоустойчивости:

- **`maxfail='0'`** — pppd шлёт PADI **бесконечно**, никогда не сдаётся. Это лечит главную боль
  холодного старта (см. ниже).
- **`keepalive='5 20'`** — LCP-эхо: 5 пропущенных × 20с → детект обрыва уже поднятого линка и
  переподнятие.

### ⚠️ ГРАБЛЯ: PPPoE не поднимается сразу после ЖЁСТКОГО обрыва питания (MAC/PADO)

**Симптом:** после cold-cut интернета нет, в логе `pppd: Timeout waiting for PADO / Unable to complete
PPPoE Discovery`. При этом старый роутер (другой MAC) подключается к тому же провайдеру мгновенно.

**Причина:** при обрыве питания PPPoE-сессия рвётся без PADT → концентратор провайдера держит
«висящую» сессию, **привязанную к MAC роутера**, и подавляет ответ PADO для этого MAC, пока сессия не
состарится (обычно 1–3 минуты). Другой MAC (старый роутер) сессии не имеет → PADO приходит сразу.
Тёплый `reboot` проблемы не даёт: pppd успевает послать PADT и сессия освобождается. **Это не наш
конфиг — это поведение AC провайдера.**

**Решение (двойная страховка, оба применены):**
1. `maxfail=0` — pppd сам долбит PADI, пока сессия не стухнет, потом подключается.
2. **WAN-watchdog** — `wan-watchdog.sh` (в этой папке) + cron `*/2 * * * *`: если WAN не `up` — `ifup wan`.
   Гарантирует переподнятие, даже если pppd залипнет. Установка — в шапке скрипта. Проверять crond
   через `ps w | grep cron` (не `pgrep -x crond` — даёт ложный НЕТ сразу после старта).

После второго cold-ребута PPPoE поднялся чисто с первой попытки (загрузка ~84с дала провайдеру время
отпустить сессию) — `maxfail=0` в бой не вступил, но остаётся страховкой вместе с watchdog.

**NB про торренты и ребут:** НЕ делать перед перезагрузкой «флаш resume» через torrent-stop→start —
`stop` пишет на диск состояние *paused*, и торрент поднимется остановленным. `.torrent` и так на диске,
готовый файл transmission перепроверит, а работающий торрент сам сохраняет running-состояние.

**Клиентские конфиги и трекеры:** список трекеров для туннеля синхронизирован между роутером
(`flint2-singbox.json`) и desktop-клиентами (`singbox-profile.json`, `mac-app-profile.json`):
rutracker + `nnmclub`/`nnm-club.*`, `kinozal.*`, `rutor.*`/`new-rutor.org`. iPhone/mom (full-tunnel)
покрывают трекеры автоматически (всё не-`.ru` → туннель).
