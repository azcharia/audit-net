# Architecture & Measurement Methodology

`audit-net` is designed as a **layered, fault-isolating diagnostic pipeline**. Rather than relying on a single speed test score, it probes each network boundary sequentially so latency, packet loss, and throughput limits are attributed to the exact physical or software layer responsible.

---

## 1. Signal-Flow & Fault Isolation Model

Every residential connection traverses up to five distinct boundaries:

```mermaid
flowchart LR
    OS["1. Client OS Stack<br/>TCP Auto-Tuning, CUBIC, RSS/RSC, DoH"] --> NIC["2. Client Wi-Fi / LAN NIC<br/>PHY, Preferred Band, Packet Errors"]
    NIC --> H1["3. Hop 1: Gateway / Repeater<br/>RF Channel, Power-Save, MCC vs SCC"]
    H1 --> H2["4. Hop 2: Main Router / ONT<br/>2.4/5 GHz Radio, Optical/DOCSIS, SQM"]
    H2 --> ISP["5. ISP BRAS & Backbone<br/>CGNAT, Routing, UDP/53 Hijacking"]
```

Each phase of `audit-net` isolates specific boundaries:

| Phase | Boundaries Tested | Primary Question Answered |
| :--- | :--- | :--- |
| **Phase 1: Wi-Fi Link & RF** | Layer 2 (Client NIC ↔ Hop 1) + Surrounding RF | Is the link throttled by legacy PHY, 2.4 GHz lock, weak RSSI, packet errors, or co-channel AP congestion? |
| **Phase 2: Idle Latency & Topology** | Hop 1 vs Hop 2 vs Hop 3–5 (`1.1.1.1`) | Where does idle jitter or packet loss begin? Is there hidden Double-NAT, a locally-administered MAC relay, VPN/proxy overhead, or a local bandwidth hog? |
| **Phase 3: DNS & TCP Stack** | OS Resolver ↔ Recursive DNS + OS Kernel TCP | Is DNS latency inflated by a slow gateway relay or transparent ISP UDP/53 hijacking? Is the OS TCP receive window or congestion control misconfigured? |
| **Phase 4: Load & Bufferbloat** | End-to-End 1-Stream vs Multi-Stream Saturation | Is single-stream throughput capped by RWIN/BDP? How severely does latency inflate (`RPM`) under downlink and uplink saturation? |

---

## 2. Why Strict Sequential Execution Is Mandatory

Running ping/DNS concurrently with throughput measurements invalidates the entire audit:
- **Contaminated Idle Baseline:** Even 2–3 Mbps of background upload on an unmanaged consumer queue can add 80–300 ms to ICMP ping, making a healthy idle Wi-Fi hop look broken.
- **Unmeasurable Bufferbloat Delta:** Bufferbloat is defined as `Loaded Latency − Idle Latency`. Without a clean, quiet idle baseline immediately preceding load, the delta is meaningless.
- **Hidden Cooldown Artifacts:** `net_bench.mjs` inserts explicit cooldown windows (`1.5 s`–`2.5 s`) between Idle → 1-Stream DL → Multi-Stream DL → Multi-Stream UL → DoH so residual router queues drain before the next phase starts.

---

## 3. Core Technical Mechanisms in the Bundled Scripts

### `audit_windows.ps1` (Windows Phases 1–3)
- **OS Privacy Gate Respect:** Detects Windows 11 Location Services `error 5` without attempting any privilege or privacy bypass, surfacing the exact `ms-settings:privacy-location` URI for user opt-in.
- **Fresh RF Beacon Scan:** Uses the documented Windows `wlanapi.dll` `WlanScan` API (non-privileged when Location is enabled) followed by a 4-second beacon settle window so `netsh wlan show networks mode=bssid` never reports a stale cache.
- **Automatic Double-NAT & Hop 2 Isolation:** Parses Hop 2 from `tracert -d -h 5`; if Hop 2 is an RFC1918 private address distinct from Hop 1, automatically runs a dedicated 10-packet idle ping against Hop 2 and checks Hop 1's ARP MAC second hex nibble (`2/6/A/E`) to flag randomized/locally-administered MAC relays.
- **Uncached DNS & Hijacking Probe:** Queries random subdomains under a fast non-NSEC wildcard domain (`audit-<guid>.github.io`) to prevent aggressive RFC 8198 NSEC caching from skewing uncached numbers, tests the OS system resolver (`[System.Net.Dns]::GetHostAddresses`) to measure actual DoH performance, and probes `whoami.ds.akahelp.net` TXT against both `1.1.1.1` and `8.8.8.8` to detect transparent ISP UDP/53 interception.

### `audit_unix.sh` (macOS & Linux Phases 1–3)
- Mirrors the identical sequential contract using `wdutil`/`airport`/`netstat`/`scutil` on macOS and `iw`/`ip`/`nmcli` on Linux, plus `dig` for uncached DNS & `whoami.ds.akahelp.net` hijacking checks, and `sysctl` for TCP congestion control / ECN / L4S inspection.

### `net_bench.mjs` (Cross-Platform Phase 4)
- **Zero-Dependency Portability:** Built strictly on Node.js standard modules (`node:https`, `node:perf_hooks`, `node:child_process`, `node:os`).
- **1-Stream BDP Detector:** Runs a dedicated 6-second single-stream download before the 4-stream test. When `1-stream << 4-stream`, it mathematically flags TCP Receive Window (`RWIN`) or per-flow shaping limits.
- **Small Chunked Uplink (`256 KB` POSTs):** Avoids tail-truncation undercounting on low-to-medium residential uplinks (`5–20 Mbps`) where large multi-megabyte chunks remain in flight when the timer ends.
- **Dual Loaded-Latency Probes (HTTP + ICMP) & RPM:** Continuously measures both HTTPS keep-alive round-trips (every 250 ms) and ICMP pings (every 500 ms) during saturation, computing Responsiveness as `RPM = round(60000 / mean_loaded_http_rtt_ms)` aligned with RFC 9505 / Apple `networkQuality`.

---

## 4. Verification & Regression-Rollback Loop

Every configuration change follows a closed verification loop:

```text
Baseline (Phases 1–4)
   │
   ▼
Rank Bottlenecks → Apply Targeted Fixes (Local + Router/Extender)
   │
   ▼
Re-run Identical Sequential Benchmark (Phases 1–4)
   │
   ├── Every hop improved? ──► Publish Before vs. After Report
   │
   └── Any hop regressed?  ──► Isolate failing hop (e.g., Hop 2 MCC or non-Wi-Fi noise)
                               Roll back regressive setting → Re-sync channel → Re-verify
```

This loop guarantees that recommendations remain empirically grounded rather than cargo-culted from generic checklists.
