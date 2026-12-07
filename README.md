# audit-net

An **empirical, strictly sequential Wi-Fi & home network auditing skill and CLI toolkit** for AI coding agents (Antigravity, Claude Code, Codex, OpenCode) and human engineers.

Built from real-world troubleshooting where textbook assumptions failed until measured — `audit-net` isolates real bottlenecks across the **client OS TCP stack, Wi-Fi RF layer, repeater/Double-NAT hops, DNS/ISP interception, router/ONT optical health, and bufferbloat (RPM)**, skips placebo tweaks, and proves every fix with a repeatable **Before vs. After** comparison.

---

## Why `audit-net`?

Most network troubleshooting guides guess blindly or apply placebo OS registry tweaks. `audit-net` enforces four engineering invariants:

1. **Strict Sequential Execution:** Idle latency, traceroute, and DNS probes are **never** run in parallel with throughput load — preventing load pollution and cleanly separating idle RF/power-save jitter from bufferbloat.
2. **Hop-by-Hop Root-Cause Isolation:** Separates Client NIC → Hop 1 (Gateway/Repeater) → Hop 2 (Main Router/ONT) → ISP BRAS/Backbone so you fix the actual bottleneck instead of blaming the wrong device.
3. **Zero Placebo Tweaks:** Only changes OS settings backed by mathematical proof (e.g., Windows `Receive Window Auto-Tuning = disabled` capping single-stream TCP at 64 KB RWIN, or an adapter locked to `Prefer 2.4GHz band`).
4. **Empirical Regression Guard:** Every change is re-benchmarked with the exact same sequential test. If a "textbook best practice" actually regresses performance (such as forcing a single-radio phone repeater onto 5 GHz MCC, or picking a 2.4 GHz channel with hidden non-Wi-Fi noise), it is caught immediately and rolled back.

---

## 4-Phase Audit Pipeline

```mermaid
flowchart LR
    P1["Phase 1: Wi-Fi Link & RF Scan<br/>PHY, Band, Ch, Width, RSSI, NIC Props"] --> P2["Phase 2: Idle Latency & Topology<br/>GW/ONT/1.1.1.1 Ping, 5-Hop Trace, ARP/VPN"]
    P2 --> P3["Phase 3: DNS & TCP Stack Audit<br/>Uncached DNS, UDP/53 Hijack Check, RWIN/ECN"]
    P3 --> P4["Phase 4: Throughput & Bufferbloat<br/>1-Stream BDP, 4-Stream DL/UL, Loaded RPM"]
    P4 --> FIX["Ranked Bottlenecks & Targeted Fixes"]
    FIX --> VERIFY["Identical Re-Benchmark<br/>Before vs. After Table & Regression Guard"]
```

---

## Repository Structure

```text
audit-net/
├── README.md                                   # Project overview, installation & usage
├── LICENSE                                     # MIT License
├── docs/
│   ├── ARCHITECTURE.md                         # Detailed 4-phase measurement design & isolation model
│   ├── CASE_STUDY.md                           # Anonymized empirical field report (Discord 5000ms spikes -> stable)
│   └── CHANGELOG.md                            # Release history
└── skills/
    └── audit-net/
        ├── SKILL.md                            # Agent skill definition (progressive disclosure)
        ├── scripts/
        │   ├── audit_windows.ps1               # Windows Phases 1–3 sequential collector (PowerShell)
        │   ├── audit_unix.sh                   # macOS & Linux Phases 1–3 sequential collector (Bash)
        │   └── net_bench.mjs                   # Cross-platform Phase 4 throughput, BDP & RPM benchmark (Node.js)
        └── references/
            ├── diagnostic-patterns.md          # Root-cause signatures, RWIN math, MCC & non-Wi-Fi traps
            ├── router-tuning-guide.md          # Router/ONT/Extender click-by-click & SQM tuning guide
            └── report-template.md              # Standardized Baseline & Before-vs-After report template
```

---

## Installation

### 1. As an AI Agent Skill

**Antigravity (Global — available across all workspaces):**
```powershell
git clone https://github.com/azcharia/audit-net.git
Copy-Item -Recurse -Force ".\audit-net\skills\audit-net" "$HOME\.gemini\config\skills\audit-net"
```

**Claude Code / OpenCode / Skills CLI (`npx skills`):**
```bash
npx skills add https://github.com/azcharia/audit-net
```
Or copy `skills/audit-net/` directly into your agent's `skills/` directory (`.agents/skills/audit-net/` for workspace-local Antigravity).

### 2. Standalone CLI Usage (No AI Agent Required)

Requirements:
- **Phase 4 Benchmark:** Node.js 18+ (zero npm dependencies — uses built-in `node:https` & `node:perf_hooks`).
- **Windows Phases 1–3:** PowerShell 5.1+ or PowerShell 7+ (enable Windows Location Services temporarily at `ms-settings:privacy-location` if `netsh wlan` returns `error 5`).
- **macOS / Linux Phases 1–3:** `bash`, `ping`, `traceroute`, `dig`, and native `networkQuality -v` (macOS) or `iw`/`nmcli` (Linux).

**Windows:**
```powershell
# Step 1: Run Phases 1–3 (strictly idle)
powershell -ExecutionPolicy Bypass -File .\skills\audit-net\scripts\audit_windows.ps1

# Step 2: Run Phase 4 AFTER Step 1 finishes
node .\skills\audit-net\scripts\net_bench.mjs
```

**macOS / Linux:**
```bash
# Step 1: Run Phases 1–3 (strictly idle)
bash ./skills/audit-net/scripts/audit_unix.sh

# Step 2: Run Phase 4 AFTER Step 1 finishes
networkQuality -v                         # macOS native
node ./skills/audit-net/scripts/net_bench.mjs   # Linux or cross-platform 1-stream BDP check
```

**`net_bench.mjs` CLI Options:**
```text
--streams <n>           Concurrent streams for DL/UL load (default: 4)
--duration <sec>        Duration per DL/UL load phase in seconds (default: 10)
--single-duration <sec> Duration for 1-stream BDP/RWIN check in seconds (default: 6)
--ping-target <ip>      ICMP target during idle/load probes (default: 1.1.1.1)
--skip-doh              Skip Cloudflare DoH uncached probe
--json                  Emit machine-readable JSON only
```

---

## Real-World Impact (Summary)

In the inaugural empirical audit documented in [docs/CASE_STUDY.md](./docs/CASE_STUDY.md) (multi-wall residential setup with a fiber GPON ONT + single-radio smartphone repeater + Windows Wi-Fi 6 laptop):

| Metric | Before | After | Key Fix |
| :--- | :--- | :--- | :--- |
| **Downlink 1-Stream** | `8.03 Mbps` | **`10.24 Mbps` (+27.5%)** | Restored Windows TCP `Auto-Tuning=normal` + `CUBIC` (removed 64 KB RWIN cap) |
| **Gateway Ping (Idle, 30 pkt)** | `31 ms` avg | **`23 ms` avg (-26%)** | Channel hygiene + disabled unused hidden ISP SSID + clean re-association |
| **ONT Hop 2 Ping** | `6–13 ms` *(spiked to `3,198 ms` on noisy Ch 11)* | **`4–9 ms` (avg `6 ms`, 0% loss)** | Empirical channel validation caught non-Wi-Fi noise on Ch 11 → locked Ch 6 |
| **`1.1.1.1` Idle Loss & Jitter** | `3%` loss (`20%` pre-load), `31–62 ms` | **`0%` loss, `29–34 ms` (avg `31.7 ms`)** | Eliminated single-radio MCC trap & restored clean SCC sync |
| **Active DNS (Uncached)** | `72.4 ms` (UDP/53 hijacked by ISP) | **`42.5 ms` median (Encrypted DoH)** | Detected transparent UDP/53 hijacking via `whoami.ds.akahelp.net` → enabled DoH |
| **Real-World UX (Discord + 720p Stream)** | Ping spikes up to **`5,000 ms`** | **Completely stable, zero disruption** | Combined TCP, DNS/DoH, SSID cleanup & empirically verified RF channel |

---

## Documentation

- [docs/ARCHITECTURE.md](./docs/ARCHITECTURE.md) — Measurement methodology, invariants, and layer-by-layer isolation architecture.
- [docs/CASE_STUDY.md](./docs/CASE_STUDY.md) — Complete anonymized empirical field report, including regressions caught and rolled back.
- [skills/audit-net/SKILL.md](./skills/audit-net/SKILL.md) — Core skill prompt & workflow instructions.
- [skills/audit-net/references/diagnostic-patterns.md](./skills/audit-net/references/diagnostic-patterns.md) — Deep-dive catalog of verified network failure modes.
- [skills/audit-net/references/router-tuning-guide.md](./skills/audit-net/references/router-tuning-guide.md) — Router, ONT, extender, and SQM tuning reference.

---

## License

[MIT](./LICENSE) © 2026 azcharia
