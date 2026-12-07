# Standardized Audit Report & Before-vs-After Template

Use this structure when delivering the baseline audit and the post-fix verification report. Match the user's language (English or Indonesian).

---

## Part A: Initial Baseline Audit Report

### 1. Baseline Summary (Exact Measurements)

| Category | Metric | Measured Value |
| :--- | :--- | :--- |
| **Wi-Fi Link & RF** | Adapter / Driver | `<model> (<driver>)` |
| | SSID / PHY / Security | `<ssid>` \| `<802.11n/ac/ax/be>` \| `<WPA2/WPA3>` |
| | Band / Channel / Width | `<2.4/5/6 GHz>` \| `Ch <N>` \| `<20/40/80/160 MHz>` |
| | Link Speed (RX/TX) & RSSI/SNR | `<rx/tx Mbps>` \| `<rssi dBm>` (`<signal %>`) |
| | Packet Errors & NIC Traps | `RX/TX errors: <N>` \| `<Preferred Band / Roaming>` |
| | RF Congestion Scan | `2.4 GHz: Ch1(<n>), Ch6(<n>), Ch11(<n>)` \| `5 GHz: <summary>` *(or note OS permission gate)* |
| **Topology & Idle Latency** | Hop-by-Hop (`tracert`, 5 hops) | `Hop 1: <gw> (<ms>) -> Hop 2: <router/isp> (<ms>) -> ...` |
| | Gateway Ping (30 pkt) | `Min <ms> / Avg <ms> / Max <ms> / Loss <%>` |
| | Hop 2 Router Ping *(if Double-NAT)* | `Min <ms> / Avg <ms> / Max <ms> / Loss <%>` |
| | `1.1.1.1` Ping (30 pkt, IPv4 / IPv6) | `Min <ms> / Avg <ms> / Max <ms> / Loss <%>` \| IPv6: `<active/inactive>` |
| | Idle Traffic / VPN / Proxy / WLAN Logs | `<rx/tx kbps>` \| VPN/Proxy: `<none/active>` \| Disconnects: `<summary>` |
| **DNS & Hijacking** | Active DNS vs `1.1.1.1` / `8.8.8.8` / Router | `Active: <avg ms>` \| `1.1.1.1: <avg ms>` \| `8.8.8.8: <avg ms>` \| `Router: <avg ms>` |
| | ISP UDP/53 Hijacking (`akahelp`) | `<Not detected / Detected -> ISP IP; DoH required>` |
| **Throughput & Bufferbloat** | Idle Latency (HTTP / ICMP) | `HTTP median <ms> (avg <ms>)` \| `ICMP avg <ms> (<loss %>)` |
| | Downlink (1-Stream / 4-Stream) | `<mbps> Mbps` (1-stream) / `<mbps> Mbps` (4-stream) |
| | Downlink Loaded Latency & RPM | `Avg <ms> (Max <ms>, +<bloat ms>)` \| **`<N> RPM`** |
| | Uplink (4-Stream) & Loaded RPM | `<mbps> Mbps` \| `Avg <ms> (Max <ms>, +<bloat ms>)` \| **`<N> RPM`** |
| | OS TCP Stack & ECN / L4S | `Auto-Tuning: <state>`, `Congestion: <CUBIC/CTCP/BBR>`, `ECN: <state>`, `L4S: <state>` |

### 2. Top Real Bottlenecks (Ranked by Impact)
1. **[Critical — #1] `<Root Cause>`** — `<Exact measured proof and impact>`
2. **[High — #2] `<Root Cause>`** — `<Exact measured proof and impact>`
3. **[Medium — #3] `<Root Cause>`** — `<Exact measured proof and impact>`

### 3. Action Plan: Safe Local Quick Wins vs. Router/Modem Fixes
- **Local Quick Wins:** `<Exact commands/settings — zero placebo tweaks>`
- **Router / ONT / Extender Fixes:** `<Exact cleanest channels, width, WMM/OFDMA, guest SSID cleanup, optical/DOCSIS health check, SQM>`
- **Request for Click-by-Click Guidance:** Ask for router/ONT model, any intermediate repeater/extender, and a screenshot/paste of Wireless Settings & Optical/Modem Status.

---

## Part B: Post-Fix Verification (Before vs. After)

| Metric | Before (Baseline) | After (Verified) | Delta / Verdict |
| :--- | :--- | :--- | :--- |
| **Band / Channel / PHY / Link Speed** | `<before>` | `<after>` | `<verdict>` |
| **Ping Gateway (30 pkt)** | `<before>` | `<after>` | `<delta %>` |
| **Ping Hop 2 ONT *(if Double-NAT)*** | `<before>` | `<after>` | `<delta>` |
| **Ping `1.1.1.1` (30 pkt, Idle + Loss)** | `<before>` | `<after>` | `<delta>` |
| **Active DNS Uncached (DoH/UDP)** | `<before>` | `<after>` | `<delta>` |
| **Downlink (1-Stream / 4-Stream)** | `<before>` | `<after>` | `<delta %>` |
| **Uplink (4-Stream)** | `<before>` | `<after>` | `<delta %>` |
| **Downlink Loaded Latency / RPM** | `<before>` | `<after>` | `<verdict>` |
| **Uplink Loaded Latency / RPM** | `<before>` | `<after>` | `<verdict>` |
| **Modem / Optical Health** | `<before>` | `<after>` | `<Healthy / Action needed>` |

Always close with:
1. **Verified Improvements** (what measurably improved).
2. **Honest Remaining Limits** (any hardware ceiling, regression rolled back, or physical topology constraint).
3. **Next Practical Upgrade Path** (only if hardware limits remain).
