# Установка на устройства

Пошаговый гайд по установке туннеля на **iPhone/iPad**, **macOS** и **Windows**.
Топология и серверы — в [INFRA.md](INFRA.md); источник правды по инфраструктуре именно там.

## Что нужно знать перед установкой

- **Вход:** Yandex Cloud `ENTRY_SERVER_IP:45821` (Hysteria2 + Salamander, UDP).
- **Выход:** Hetzner Helsinki `EXIT_SERVER_IP` → интернет с `loc=FI`.
- **Проверка после установки (в любом браузере):** открой **не-`.ru`** чекер — [whoer.net](https://whoer.net) или [ipinfo.io](https://ipinfo.io) — в туннельном режиме должен показать финский IP `EXIT_SERVER_IP` (`loc=FI`).
- ⚠️ Чекер на `.ru`-домене (например `2ip.ru`) покажет **реальный** IP, а не финский — это нормально: правило `.ru/.рф → direct` уводит российские сайты мимо туннеля. Это, наоборот, проверка, что `.ru`-исключение работает.

**Режимы** (где есть переключатель — macOS/Windows):

| Режим | Что идёт через VPS |
|---|---|
| **Off** | ничего, весь трафик напрямую (реальный IP) |
| **AI** | AI-сервисы + соцсети/YouTube/rutracker; остальное напрямую |
| **Full** | всё, кроме `.ru`/`.рф`/LAN |

На **iPhone** профиль упрощённый — **всегда Full** (всё через VPS кроме `.ru`), без переключателя.

### Где взять файлы конфигов (`*.json`)

Конфиги лежат в **приватном репо** `github.com/lordoffiery/ai-tunnel`. Способы получить:
- **Проще всего** — уже склонированный репо на маке (`~/ai-tunnel`); оттуда `mac-app-profile.json` берётся напрямую, а `iphone-profile.json` — AirDrop'ом на телефон.
- Нет репо на маке — склонировать: `git clone git@github.com:lordoffiery/ai-tunnel.git ~/ai-tunnel` (нужен доступ к репо + SSH-ключ на GitHub).
- С телефона без мака — открыть репо в приложении **GitHub** (залогинившись) → файл `iphone-profile.json` → «⋯» → **Download** / share → **Save to Files**.

---

## iOS (iPhone / iPad)

Клиент — **официальное приложение sing-box** (SagerNet/sing-box), раздаётся через **TestFlight** (в РФ App Store его сейчас нет). Нужен **iOS 15+** и Apple ID региона **не** «материковый Китай».

### 1. Поставить TestFlight (менеджер бет от Apple)
App Store → найти **TestFlight** (издатель Apple) → установить. Прямая ссылка: **https://apps.apple.com/app/testflight/id899247664**

### 2. Поставить приложение sing-box через бету
1. Открой **на самом iPhone** ссылку-приглашение: **https://testflight.apple.com/join/K5dvMHTq**
2. Откроется TestFlight → **Accept** → **Install** приложения **sing-box**.

> ⚠️ TestFlight-сборки живут ~90 дней. Если позже приложение напишет «beta expired» — снова открой ту же ссылку/TestFlight и обнови на свежий билд. Число мест в бете ограничено; если «This beta is full» — напиши, поднимем.

### 3. Забросить профиль на телефон
Файл — `iphone-profile.json` (см. «Где взять файлы конфигов» выше). Любым способом:
- **AirDrop** с мака (из `~/ai-tunnel`) → в диалоге «Открыть в…» выбрать **sing-box**, либо
- положить в **iCloud Drive / Файлы** (или скачать в Файлы из GitHub) и открыть оттуда.

### 4. Импортировать и включить
1. В приложении **sing-box** → вкладка **Profiles** → **New Profile** (`+`).
2. **Type: Local** → **Import from file** → выбери `iphone-profile.json` → имя (например `AI Tunnel`) → **Create**.
3. Вкладка **Dashboard** → тумблер **On**. Первый раз iOS попросит разрешить VPN-конфигурацию (Face ID / пароль) — разреши.
4. Проверь: открой `whoer.net` → IP `EXIT_SERVER_IP` (Финляндия).

> Профиль — современной схемы (sing-box ≥1.12). Старое приложение **sing-box VT** и файл `mom-profile.json` — легаси, не смешивать.

---

## macOS

Клиент — **официальное приложение SFM** (sing-box for Mac), standalone-сборка (в App Store в РФ нет — ставится через **Homebrew**). Нужен **macOS 13+**.

### 0. Homebrew (если ещё не стоит)
Проверить: `brew --version`. Если команды нет — поставить с [brew.sh](https://brew.sh):
```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

### 1. Установить приложение SFM
```bash
brew install --cask sfm
```
Каск скачает `SFM-<версия>-Universal.pkg` с GitHub (SagerNet/sing-box-for-apple) и поставит `/Applications/SFM.app` (спросит пароль — ставит `.pkg`).

### 2. Импортировать профиль
1. Запусти **SFM** (Launchpad или `/Applications/SFM.app`).
2. Вкладка **Profiles** → **New Profile** (`+`) → **Type: Local** → **Import from file** → выбери `~/ai-tunnel/mac-app-profile.json` → **Create**.

### 3. Включить и выбрать режим
1. Вкладка **Dashboard** → тумблер **On**. Первый раз macOS попросит разрешить VPN/сетевое расширение: **System Settings → Privacy & Security → Allow** (+ пароль/Touch ID).
2. Режимы — вкладка **Groups**, два селектора `ai` и `rest`:
   - **Off** — `ai`: direct, `rest`: direct
   - **AI** — `ai`: **gateway**, `rest`: direct
   - **Full** — `ai`: **gateway**, `rest`: **gateway**
3. Проверь: `whoer.net` в Full → `EXIT_SERVER_IP`.

### ⚠️ Если это рабочий (корпоративный) мак
Личный туннель **конфликтует с корпоративным VPN** и его нельзя держать включённым постоянно:
- Корп-VPN — full-tunnel: пока он включён, наш туннель не может выйти наружу (весь трафик, включая до сервера, ловит таймаут).
- AI-домены на корп-маке перехватывает корп split-DNS (splitty) и уводит на корп-инспекцию — через наш туннель они не пойдут, и это by design (не обходим).

Практика на корп-маке: **on-demand только под заблокированные соцсети/видео** — выключил корп-VPN → включил SFM → посмотрел → выключил SFM → вернул корп-VPN. Гаси SFM **тумблером в приложении** (не `kill`); если после этого корп-домены затупят — передёрни Wi-Fi. Полноценный «туннель для всего» — на не-корп машине.

**Снести:** `brew uninstall --cask sfm` + убрать VPN-конфиг «SFM» в System Settings → VPN.

---

## Windows

Официального GUI-приложения sing-box под Windows нет, поэтому туннель работает на **CLI-ядре** с нашей обвязкой: трей-переключатель + автозапуск через Scheduled Tasks. Ставится одним кликом.

### 1. Забрать репозиторий и ядро sing-box
1. Склонируй/обнови репо (`git pull`) в удобную папку.
2. Скачай ядро sing-box: [SagerNet releases](https://github.com/SagerNet/sing-box/releases) → последний стабильный **`sing-box-<версия>-windows-amd64.zip`** → распакуй → положи **`sing-box.exe` в корень папки репо** (рядом с `singbox-profile.json`). Установщик ищет его именно там.

### 2. Установить одним кликом
Дважды кликни **`Install AI Tunnel.cmd`** в корне → подтверди **UAC**. Это:
- зарегистрирует автозапуск туннеля и трея при входе в систему;
- создаст ярлык **«AI Tunnel»** на рабочем столе (поднимает туннель без UAC);
- запустит sing-box скрыто (без окна консоли) — всё управление через кружок в трее.

### 3. Пользоваться
В системном трее появится кружок: ⚪ **Off** / 🟡 **AI** / 🟢 **Full** / 🔴 остановлен.
- **ПКМ по иконке** → выбрать режим (мгновенно, без UAC).
- Есть также режим **RU-exit** (выход с российского IP YC — стабильная прокся, когда провайдер шалит с пингом до заграницы).
- «Start/Stop tunnel» — спросят UAC (управляют задачей ядра).

Проверь: `whoer.net` в Full → `EXIT_SERVER_IP`.

**Снести всё:** двойной клик **`Uninstall AI Tunnel.cmd`**.

> `.ps1`-файлы обвязки — строго ASCII: Windows PowerShell 5.1 читает скрипты как ANSI без BOM, кириллица/тире ломают парсер. При правке скриптов это держать в уме.

---

## Обновление профиля после смены конфига

Если поправили `.json`-конфиг в репо (`git pull`):
- **iPhone:** переимпортировать `iphone-profile.json` в приложении → тумблер OFF/ON.
- **macOS:** переимпортировать `mac-app-profile.json` в SFM (или Profiles → Update) → переключить тумблер.
- **Windows:** `git pull` → в трее **Stop → Start** (сам трей/задачи трогать не надо, поменялся только конфиг). Если менялись задачи/трей — переустановить через `Install AI Tunnel.cmd`.
