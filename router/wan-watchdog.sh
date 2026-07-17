#!/bin/sh
# WAN watchdog для Flint 2 (OpenWrt): переподнимает PPPoE, если он лёг.
# Само-восстановление после отключений питания (провайдер держит зависшую
# PPPoE-сессию на MAC роутера, PADO приходит не сразу — pppd/maxfail=0 ретраит,
# а этот сторож дополнительно дёргает ifup, если WAN всё же не поднялся).
# Установка: положить в /root/wan-watchdog.sh (chmod +x) и в /etc/crontabs/root:
#   */2 * * * * /root/wan-watchdog.sh
# затем: /etc/init.d/cron enable && /etc/init.d/cron start
[ "$(uci -q get network.wan.proto)" = "pppoe" ] || exit 0
ifstatus wan 2>/dev/null | grep -q '"up": true' || { logger -t wan-watchdog "wan down -> ifup wan"; ifup wan; }
