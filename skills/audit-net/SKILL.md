---
name: audit-net
description: >-
  Use when diagnosing slow Wi-Fi, high ping, jitter spikes (e.g., Discord, gaming, video calls,
  live streaming), packet loss, bufferbloat, intermittent disconnects, or home/office network
  bottlenecks on Windows, macOS, or Linux. Runs strictly sequential 4-phase empirical benchmarks
  (Wi-Fi RF scan, hop-by-hop idle latency, DNS & ISP hijacking audit, and throughput/RPM
  bufferbloat testing), isolates real hardware/RF/TCP bottlenecks while skipping placebo tweaks,
  guides router/ONT/extender fixes, and verifies every change with an identical Before-vs-After
  comparison table.
metadata:
  category: diagnostics
  version: "1.0.0"
  triggers: wifi, network audit, slow internet, high ping, jitter, bufferbloat, packet loss, dns latency, router settings, discord lag
---

# audit-net — Empirical Home & Wi-Fi Network Audit

Run an evidence-first, strictly sequential network audit that isolates **where** latency, jitter, packet loss, or speed caps actually originate (client OS stack, Wi-Fi RF hop, repeater/Double-NAT hop, router/ONT, or ISP), applies only verifiable fixes (never placebo OS tweaks), and validates every change with a repeatable **Before vs. After** benchmark.

## Non-Negotiable Invariants

1. **Strict Sequential Execution (Never Overlap Idle & Load Tests):**
   - Never run idle pings, traceroutes, or DNS benchmarks in parallel with download/upload throughput tests. Concurrent traffic pollutes idle latency and makes it impossible to distinguish idle RF/power-save jitter from load-induced bufferbloat.
2. **Evidence Before Claims (Never Guess RF Channels or Assume a Fix Helped):**
   - If an OS permission gate blocks Wi-Fi details (e.g., Windows 11 Location Services `error 5` on `netsh wlan`), report the block clearly and instruct the user how to enable it temporarily — never bypass OS controls and never fabricate channel or SNR readings.
   - Never assume a "textbook best practice" improved the link. Always re-run the exact same sequential benchmark after every change. If a metric regresses (e.g., single-radio MCC penalty or non-Wi-Fi interference on a new channel), report the regression honestly and roll back immediately.
3. **Skip Placebo OS Tweaks:**
   - Do not recommend registry snake-oil (Nagle/TCPAckFrequency hacks, QoS bandwidth-reservation myths, DNS flush rituals). Only touch OS settings when measurements prove a broken configuration (for example, Windows `Receive Window Auto-Tuning = disabled` capping single-stream TCP to 64 KB RWIN, or an adapter locked to `Prefer 2.4GHz band`).

---

## 4-Phase Sequential Workflow

### Phase 1: Wi-Fi Link, Adapter Configuration & RF Congestion
Collect active link metadata, packet errors, NIC advanced settings, and competing APs per channel/band:
- **Windows:** Run `./scripts/audit_windows.ps1` (covers Phases 1–3 sequentially; triggers a fresh `WlanScan` when Location Services is enabled so stale scan caches do not hide nearby APs).
- **macOS / Linux:** Run `./scripts/audit_unix.sh` (covers Phases 1–3 sequentially).
- Verify:
  - PHY mode (`802.11n/ac/ax/be`), band (`2.4 / 5 / 6 GHz`), channel, width (`20 / 40 / 80 / 160 MHz`), RSSI/SNR, TX/RX link rate, and interface packet errors/discards.
  - Client NIC traps: `Preferred Band` forced to 2.4 GHz, `Roaming Aggressiveness` extremes, disabled `802.11ax`, or outdated drivers.
  - Competing AP counts per channel/band (2.4 GHz strictly 1/6/11; 5 GHz non-DFS 36–48 & 149–161).

### Phase 2: Hop-by-Hop Idle Latency, Topology & Stability
Executed **while idle** (zero parallel throughput load):
- Ping default gateway (**30 packets**) and `1.1.1.1` (**30 packets**, plus IPv6 `2606:4700:4700::1111` if global IPv6 is active).
- Run a **5-hop traceroute** (`tracert -d -h 5` / `traceroute -n -m 5`) to separate Wi-Fi/LAN jitter from ISP latency.
- **Double-NAT & Relay Check:** If Hop 2 is also a private RFC1918 router (e.g., `192.168.100.1` behind `10.x.x.x`), immediately ping **Hop 2 directly (10–15 packets)** and inspect Hop 1's ARP MAC second hex nibble (`2/6/A/E` = locally-administered / randomized MAC — classic phone hotspot or soft-AP repeater fingerprint).
- Check for idle bandwidth hogs (2-second interface byte delta), active VPNs/proxies, and recent OS WLAN disconnect/roam event logs (e.g., Windows `Microsoft-Windows-WLAN-AutoConfig/Operational` Events `8001/8002/8003`).

### Phase 3: DNS Latency, Hijacking Check & OS TCP Stack Audit
- Inspect configured DNS servers and compare **5 uncached lookups** (using unique random subdomains on a fast non-NSEC wildcard domain such as `<rand>.github.io`) across: current/gateway DNS, upstream router (if Double-NAT), `1.1.1.1`, `8.8.8.8`, and the OS system resolver (to confirm DoH when enabled).
- **Transparent ISP UDP/53 Hijacking Check:** Query `whoami.ds.akahelp.net` TXT against both `1.1.1.1` and `8.8.8.8`. If both return the same non-Cloudflare/non-Google ISP IP, plaintext UDP/53 is being intercepted — setting plain `1.1.1.1` will not reach Cloudflare unless **DNS-over-HTTPS (DoH)** or **DoT** is enabled.
- **OS TCP Stack & ECN/L4S Audit:**
  - Windows: Inspect `netsh interface tcp show global` and `Get-NetTCPSetting`. Flag `Receive Window Auto-Tuning Level = disabled`, `RSS/RSC/Timestamps = disabled`, or legacy `CTCP` congestion control.
  - macOS / Linux: Inspect `sysctl` ECN, L4S, congestion control (`cubic`/`bbr`), and `default_qdisc` (`fq_codel`/`cake`).

### Phase 4: Throughput, Single-Stream BDP & Bufferbloat (RPM)
Run **after Phases 1–3 finish**:
- **macOS (preferred if available):** Run `networkQuality -v` and optionally `./scripts/net_bench.mjs` for 1-stream BDP comparison.
- **Windows / Linux / Cross-Platform:** Run:
  ```bash
  node skills/audit-net/scripts/net_bench.mjs
  ```
- This executes sequentially:
  1. Idle HTTP + ICMP baseline (10 samples each)
  2. **1-stream Downlink** (6 s) — directly exposes 64 KB RWIN / BDP caps when `1-stream << multi-stream`
  3. **4-stream Downlink** (10 s) + loaded HTTP/ICMP latency + Downlink **RPM** (`60000 / mean_loaded_http_rtt_ms`)
  4. **4-stream Uplink** (10 s) + loaded HTTP/ICMP latency + Uplink **RPM**
  5. Uncached Cloudflare **DoH** probe (4 queries)

---

## Diagnostic Analysis & Remediation Delivery

Before recommending changes, consult `./references/diagnostic-patterns.md` for known traps (single-radio MCC sawtooth regression, non-Wi-Fi 2.4 GHz interference blindspot, CSA channel desync, RWIN 64 KB math, and the TCP-vs-bufferbloat paradox) and `./references/router-tuning-guide.md` for hardware-specific click-by-click settings.

Structure your output using `./references/report-template.md`:
1. **Baseline Summary Table:** Exact measured numbers across Phases 1–4 (explicitly marking any OS-gated fields).
2. **Top Real Bottlenecks Ranked by Impact:** Tie every bottleneck directly to measured numbers.
3. **Safe Local Quick Wins vs. Router/Modem/Topology Fixes:**
   - **Local:** Restore broken TCP stack (`autotuninglevel=normal`, `rss`, `timestamps`, `rsc`, `cubic`), fix NIC `Preferred Band`, configure DNS + DoH (both Primary & Alternate!) if UDP/53 is hijacked.
   - **Router/ONT:** Unlock 80 MHz (or 160 MHz only if clean) on 5/6 GHz; lock 2.4 GHz to 20 MHz on the cleanest of channels `1/6/11`; enable Wi-Fi 6 / OFDMA / WMM; separate 2.4/5 GHz SSIDs if band steering hurts stability; disable unused/hidden guest or ISP SSIDs; inspect GPON `RX Optical Power` (`-15` to `-25 dBm`) or DOCSIS power/SNR/uncorrectables; advise on SQM (`CAKE`/`fq_codel`) or dedicated 2×2 Client Bridge + LAN cable when wall cabling from the main router is impossible.
4. **Request Router Context:** Ask for the exact router/ONT model (and any repeater/extender in between) or a screenshot/paste of its Wireless Settings and Optical/Modem Status pages to provide exact click-by-click instructions.

---

## Mandatory Before-vs-After Verification Loop

After the user applies changes:
1. Re-run the **exact same sequential benchmark** (Phases 1–3 script → Phase 4 `net_bench.mjs` / `networkQuality -v`).
2. Output a **Before vs. After** comparison table showing every metric and its exact delta.
3. **Regression Guard:** If any hop regressed (for example, Hop 2 jumped +40 ms after switching a single-radio phone hotspot to 5 GHz, or a new 2.4 GHz channel caused multi-second stalls on Hop 2 due to non-Wi-Fi interference), diagnose the root cause immediately, roll back only the regressive setting, verify channel re-sync (toggle hotspot/repeater off/on after router channel changes), and re-benchmark to confirm net improvement.

---

## Bundled Resources

- **Scripts:**
  - `./scripts/audit_windows.ps1` — Deterministic Phases 1–3 collector for Windows.
  - `./scripts/audit_unix.sh` — Deterministic Phases 1–3 collector for macOS & Linux.
  - `./scripts/net_bench.mjs` — Zero-dependency Node.js Phase 4 throughput, 1-stream BDP, bufferbloat (RPM), and DoH benchmark.
- **References (load on demand):**
  - `./references/diagnostic-patterns.md` — Root-cause signatures, math, and regression traps.
  - `./references/router-tuning-guide.md` — Click-by-click router, ONT, extender, and SQM tuning guidance.
  - `./references/report-template.md` — Exact baseline and Before-vs-After markdown tables.
