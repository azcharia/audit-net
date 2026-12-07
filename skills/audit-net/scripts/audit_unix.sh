#!/usr/bin/env bash
# audit-net Phases 1-3 Sequential Collector for macOS & Linux.
#
# Runs strictly sequential, non-overlapping diagnostics:
#   Phase 1: Wi-Fi PHY, band, channel, width, RSSI/noise, interface errors & nearby RF scan
#   Phase 2: Hop-by-hop idle latency (Gateway 30 pkt, Hop 2 if Double-NAT, 1.1.1.1 30 pkt,
#            IPv6 check, 5-hop traceroute), ARP local-MAC check, VPN/proxy check
#   Phase 3: DNS uncached latency comparison & ISP UDP/53 hijacking check + TCP/ECN audit
#
# Run Phase 4 afterward:
#   macOS: networkQuality -v
#   Linux/macOS fallback: node scripts/net_bench.mjs

set -u

PING_COUNT="${1:-30}"
OS="$(uname -s)"

section() {
  printf "\n====================================================================\n"
  printf "  %s\n" "$1"
  printf "====================================================================\n"
}

check_local_mac() {
  local mac="${1:-}"
  local clean
  clean="$(echo "$mac" | tr -d ':-' | tr '[:lower:]' '[:upper:]')"
  local nibble="${clean:1:1}"
  case "$nibble" in
    2|6|A|E) echo "true (locally-administered / randomized MAC — possible phone hotspot or soft-AP)" ;;
    *) echo "false" ;;
  esac
}

section "PHASE 1: WI-FI LINK, INTERFACE ERRORS & RF SCAN ($OS)"

if [[ "$OS" == "Darwin" ]]; then
  WIFI_DEV="$(networksetup -listallhardwareports 2>/dev/null | awk '/Wi-Fi|AirPort/{getline; print $2; exit}')"
  WIFI_DEV="${WIFI_DEV:-en0}"
  echo "Wi-Fi Device: $WIFI_DEV"
  if command -v wdutil >/dev/null 2>&1; then
    echo "--- wdutil info (may require sudo on newer macOS) ---"
    wdutil info 2>/dev/null | grep -E "SSID|BSSID|RSSI|Noise|Tx Rate|PHY Mode|Channel|Security|MCS" || echo "[INFO] Run 'sudo wdutil info' for full Wi-Fi PHY/SNR details."
  fi
  if [[ -x "/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport" ]]; then
    AIRPORT="/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport"
    "$AIRPORT" -I 2>/dev/null || true
    echo "--- Nearby Networks ---"
    "$AIRPORT" -s 2>/dev/null || true
  else
    system_profiler SPAirPortDataType 2>/dev/null | head -n 60 || true
  fi
  echo "--- Interface Errors ($WIFI_DEV) ---"
  netstat -I "$WIFI_DEV" -b 2>/dev/null || true
else
  WIFI_DEV="$(iw dev 2>/dev/null | awk '$1=="Interface"{print $2; exit}')"
  if [[ -n "${WIFI_DEV:-}" ]]; then
    echo "Wi-Fi Device: $WIFI_DEV"
    iw dev "$WIFI_DEV" link 2>/dev/null || true
    iw dev "$WIFI_DEV" info 2>/dev/null || true
    echo "--- Interface Packet Stats ---"
    ip -s link show "$WIFI_DEV" 2>/dev/null || true
    echo "--- Nearby APs (nmcli) ---"
    if command -v nmcli >/dev/null 2>&1; then
      nmcli -f SSID,BSSID,MODE,CHAN,FREQ,RATE,SIGNAL,SECURITY dev wifi list --rescan yes 2>/dev/null || true
    else
      echo "[INFO] Install nmcli or run 'sudo iw dev $WIFI_DEV scan' for nearby AP channel counts."
    fi
  else
    echo "[INFO] No active Wi-Fi interface found via 'iw dev'; checking active links:"
    ip -s link show up 2>/dev/null || true
  fi
fi

section "PHASE 2: HOP-BY-HOP IDLE LATENCY, TOPOLOGY & STABILITY"

if [[ "$OS" == "Darwin" ]]; then
  GW="$(route -n get default 2>/dev/null | awk '/gateway:/{print $2; exit}')"
else
  GW="$(ip route show default 2>/dev/null | awk '/default/{print $3; exit}')"
fi

echo "Default Gateway: ${GW:-NOT FOUND}"

if [[ -n "${GW:-}" ]]; then
  GW_MAC="$(arp -n "$GW" 2>/dev/null | awk 'NR==1 || /'"$GW"'/ {for(i=1;i<=NF;i++) if($i ~ /^([0-9a-fA-F]{1,2}:){5}[0-9a-fA-F]{1,2}$/) {print $i; exit}}')"
  if [[ -n "${GW_MAC:-}" ]]; then
    echo "Gateway MAC    : $GW_MAC | Local/Randomized: $(check_local_mac "$GW_MAC")"
  fi
  echo ""
  echo "--- Idle Ping to Gateway ($GW, $PING_COUNT packets) ---"
  ping -c "$PING_COUNT" "$GW"
fi

echo ""
echo "--- Idle Ping to 1.1.1.1 ($PING_COUNT packets) ---"
ping -c "$PING_COUNT" 1.1.1.1

echo ""
echo "--- IPv6 Connectivity Check ---"
if ping6 -c 5 2606:4700:4700::1111 >/dev/null 2>&1 || ping -6 -c 5 2606:4700:4700::1111 >/dev/null 2>&1; then
  ping -6 -c 10 2606:4700:4700::1111 2>/dev/null || ping6 -c 10 2606:4700:4700::1111
else
  echo "IPv6: Inactive or unreachable"
fi

echo ""
echo "--- 5-Hop Traceroute to 1.1.1.1 ---"
TRACERT_OUT="$(traceroute -n -m 5 -w 2 1.1.1.1 2>&1 || true)"
echo "$TRACERT_OUT"

HOP2="$(echo "$TRACERT_OUT" | awk '$1=="2"{for(i=2;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/){print $i; exit}}')"
if [[ -n "${HOP2:-}" && "$HOP2" != "${GW:-}" && "$HOP2" =~ ^(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.) ]]; then
  echo ""
  echo "[DOUBLE-NAT DETECTED] Private Hop 2 router: $HOP2"
  echo "--- Idle Ping to Hop 2 ($HOP2, 10 packets) ---"
  ping -c 10 "$HOP2"
fi

echo ""
echo "--- Proxy / VPN Environment Check ---"
env | grep -iE '^(http_proxy|https_proxy|all_proxy|no_proxy)=' || echo "No shell proxy env vars set"
if [[ "$OS" == "Darwin" ]]; then
  scutil --nwi 2>/dev/null | grep -E "utun|ipsec|ppp|VPN" || echo "No obvious active VPN tunnel"
else
  ip link show 2>/dev/null | grep -E "tun|wg|tailscale|warp" || echo "No obvious active VPN tunnel"
fi

section "PHASE 3: DNS LATENCY, HIJACKING CHECK & TCP/ECN AUDIT"

echo "--- Current DNS Servers ---"
if [[ "$OS" == "Darwin" ]]; then
  scutil --dns 2>/dev/null | grep -E "nameserver\[0\]|nameserver\[1\]" | head -n 6
else
  grep -E "^nameserver" /etc/resolv.conf 2>/dev/null || true
fi

if command -v dig >/dev/null 2>&1; then
  echo ""
  echo "--- Uncached DNS Lookup Comparison (3 queries each via random .github.io) ---"
  for target in "${GW:-}" "${HOP2:-}" "1.1.1.1" "8.8.8.8"; do
    [[ -z "$target" ]] && continue
    times=""
    for i in 1 2 3; do
      q="audit-${RANDOM}-${i}.github.io"
      t="$(dig @"$target" "$q" A +tries=1 +time=3 2>/dev/null | awk '/Query time:/{print $4}')"
      times="${times} ${t:-ERR}ms"
      sleep 0.15
    done
    printf "%-18s :%s\n" "$target" "$times"
  done

  echo ""
  echo "--- Transparent UDP/53 DNS Hijacking Check (whoami.ds.akahelp.net) ---"
  echo "[1.1.1.1] $(dig @1.1.1.1 whoami.ds.akahelp.net TXT +short 2>/dev/null | tr '\n' ' ')"
  echo "[8.8.8.8] $(dig @8.8.8.8 whoami.ds.akahelp.net TXT +short 2>/dev/null | tr '\n' ' ')"
  echo "[NOTE] If both return the exact same ISP IP, UDP/53 is hijacked; enable DoH/DoT."
else
  echo "[WARN] 'dig' not installed; skipping dig latency comparison."
fi

echo ""
echo "--- TCP Congestion Control & ECN Status ---"
if [[ "$OS" == "Darwin" ]]; then
  sysctl net.inet.tcp.ecn_initiate_out net.inet.tcp.ecn_negotiate_in net.inet.tcp.l4s 2>/dev/null || true
  echo "[DONE] Run Phase 4 next: networkQuality -v (or: node scripts/net_bench.mjs)"
else
  sysctl net.ipv4.tcp_congestion_control net.ipv4.tcp_ecn net.core.default_qdisc 2>/dev/null || true
  echo "[DONE] Run Phase 4 next: node scripts/net_bench.mjs"
fi
