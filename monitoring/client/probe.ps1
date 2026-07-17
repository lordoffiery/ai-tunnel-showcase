# AI tunnel client-segment probe (Windows). ASCII-only (PS 5.1 reads as ANSI).
# Pings YC-entry and Helsinki-exit, computes loss/RTT/jitter, writes prom metrics
# into node_exporter textfile on YC over SSH (YC scrapes them -> Grafana on YC).
#   client_yc  - me -> YC entry (last-mile + DPI)
#   client_fi  - me -> Helsinki direct (throttled direct path baseline)
$YC = "ENTRY_SERVER_IP"
$FI = "EXIT_SERVER_IP"
$Key = if ($env:AITUNNEL_SSH_KEY) { $env:AITUNNEL_SSH_KEY } else { "$env:USERPROFILE\.ssh\id_ed25519" }
$Node = ($env:COMPUTERNAME -replace '[^A-Za-z0-9_-]','')
if (-not $Node) { $Node = "win" }

# Tunnel mode via Clash API (selectors ai/rest -> direct|gateway):
#   full  = rest:gateway   -> я->DE goes THROUGH the tunnel (real e2e)
#   ai    = rest:direct, ai:gateway -> я->DE goes DIRECT
#   idle  = both direct (running but routing direct) -> я->DE DIRECT
#   off   = Clash API down (tunnel stopped)          -> я->DE DIRECT
function Get-TunnelMode {
    try {
        $rest = (Invoke-RestMethod -Uri "http://127.0.0.1:9090/proxies/rest" -TimeoutSec 3 -ErrorAction Stop).now
        $ai   = (Invoke-RestMethod -Uri "http://127.0.0.1:9090/proxies/ai"   -TimeoutSec 3 -ErrorAction Stop).now
        if ($rest -eq "gateway") { return "full" }
        elseif ($ai -eq "gateway") { return "ai" }
        else { return "idle" }
    } catch { return "off" }
}
$Mode = Get-TunnelMode

# ICMP-пинг прямого пути. Валиден в режимах off/ai/idle (трафик идёт мимо туннеля);
# в full туннель ICMP не несёт -> значения 0 (на дашборде фильтруем mode!=full).
# e2e через туннель не меряем с клиента (нечисто) -> читаем server-side как я->RU + RU->DE.
function Probe($ip, $seg) {
    $r = Test-Connection -ComputerName $ip -Count 10 -ErrorAction SilentlyContinue
    if ($r) {
        $rtts = $r | ForEach-Object { $_.ResponseTime }
        $mean = ($rtts | Measure-Object -Average).Average
        $avg = [math]::Round($mean, 2)
        $jit = [math]::Round([math]::Sqrt((($rtts | ForEach-Object { [math]::Pow($_ - $mean, 2) }) | Measure-Object -Average).Average), 2)
        $loss = [math]::Round((1 - $r.Count / 10.0) * 100, 1)
        $succ = 1
    } else { $avg = 0; $jit = 0; $loss = 100; $succ = 0 }
    @"
aitunnel_client_loss_percent{segment="$seg",host="$Node",mode="$Mode"} $loss
aitunnel_client_rtt_ms{segment="$seg",host="$Node",mode="$Mode"} $avg
aitunnel_client_jitter_ms{segment="$seg",host="$Node",mode="$Mode"} $jit
aitunnel_client_success{segment="$seg",host="$Node",mode="$Mode"} $succ
"@
}

$body = @"
# HELP aitunnel_client_loss_percent client-side packet loss per segment
# TYPE aitunnel_client_loss_percent gauge
# HELP aitunnel_client_rtt_ms client-side ping RTT (avg) per segment, direct path
# TYPE aitunnel_client_rtt_ms gauge
# HELP aitunnel_client_jitter_ms client-side RTT stddev per segment
# TYPE aitunnel_client_jitter_ms gauge
# HELP aitunnel_client_success client-side probe got replies (1/0)
# TYPE aitunnel_client_success gauge
$(Probe $YC "client_yc")
$(Probe $FI "client_fi")
"@

$tmp = [System.IO.Path]::GetTempFileName()
# LF only, no BOM, no stray CR (node_exporter textfile parser is strict).
[System.IO.File]::WriteAllText($tmp, (($body -replace "`r","").TrimEnd("`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
# scp = байт-в-байт (PS-пайп Get-Content|ssh домешивал CR в последнюю строку).
# Льём во временный .tmp и атомарно переименовываем, чтобы node_exporter не читал полузапись.
$dst = "/var/lib/node_exporter/textfile/client_$Node.prom"
scp -i $Key -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new $tmp "yc-user@${YC}:$dst.tmp"
ssh -i $Key -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new yc-user@$YC "mv $dst.tmp $dst"
Remove-Item $tmp -Force
