#!/usr/bin/env bash
# Тест relay-цепочки: клиент → вход YC(ENTRY_SERVER_IP Hysteria2) → выход Helsinki → интернет.
# Запускать на мобильном hotspot, обычный Terminal. Результат → ~/ai-tunnel/last-diag.log.
OUT="$HOME/ai-tunnel/last-diag.log"
CFG=/tmp/_relay.json; LOG=/tmp/_relay.log
SB=$(command -v sing-box || echo /opt/homebrew/bin/sing-box)
exec > "$OUT" 2>&1
cat > "$CFG" <<'JSON'
{"log":{"level":"warn","output":"/tmp/_relay.log"},
"inbounds":[{"type":"socks","tag":"s","listen":"127.0.0.1","listen_port":1099}],
"outbounds":[{"type":"hysteria2","tag":"ru","server":"ENTRY_SERVER_IP","server_port":45821,
"password":"REDACTED_HYSTERIA2_PASSWORD","obfs":{"type":"salamander","password":"REDACTED_OBFS_PASSWORD"},
"tls":{"enabled":true,"server_name":"bing.com","alpn":["h3"],"insecure":true}}]}
JSON
echo "############ ТЕСТ RELAY клиент→РУ→DE $(date) ############"
echo "IP без туннеля: $(curl -s --max-time 8 https://icanhazip.com)"
echo "UDP :45821 к YC — проба: $(echo p | nc -u -w 3 ENTRY_SERVER_IP 45821 >/dev/null 2>&1 && echo отправлено || echo -)"
"$SB" run -c "$CFG" >/dev/null 2>&1 & P=$!
sleep 6
echo "IP через relay (ждём EXIT_SERVER_IP = Helsinki): $(curl -s --socks5-hostname 127.0.0.1:1099 --max-time 22 https://icanhazip.com || echo ПУСТО)"
echo "trace (ждём loc=FI):"
curl -s --socks5-hostname 127.0.0.1:1099 --max-time 22 https://www.cloudflare.com/cdn-cgi/trace | grep -E '^ip=|^loc=' || echo "  (пусто)"
kill $P 2>/dev/null; wait $P 2>/dev/null
echo "--- лог ---"; tail -4 "$LOG" 2>/dev/null
rm -f "$CFG" "$LOG"
echo "############ КОНЕЦ ############"
