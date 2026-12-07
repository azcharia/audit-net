# Empirical Case Study: Stabilizing a Multi-Wall Home Network

> **Privacy Note:** All SSIDs, MAC addresses, device serial numbers, hostnames, and personal ISP identifiers have been anonymized. All latency, packet loss, throughput, optical power, and RPM figures are exact empirical measurements captured during the audit.

---

## 1. Environment & Symptom

- **Physical Layout:** 3-zone residential layout with solid interior walls preventing direct Ethernet cabling from the main router room:
  ```text
  [Router Room] ──(solid wall)──► [Living Room] ──(wall)──► [Bedroom]
  Fiber GPON ONT                   Smartphone Wi-Fi          Windows 11 Laptop
  (2.4 GHz only, 2x2)              Repeater (1x1 single-     (Intel Wi-Fi 6 AX201)
                                   radio, Double-NAT)
  ```
- **User-Reported Symptom:** Severe instability during real-time apps — while on Discord watching a friend's 720p stream, ping spiked up to **`5,000 ms`** with frequent disruptions.

---

## 2. Phase 1–4 Baseline Findings

Running the strictly sequential audit exposed **four distinct, measurable bottlenecks** — zero guesswork:

| Layer | Measured Baseline | Root Cause |
| :--- | :--- | :--- |
| **Client OS TCP Stack** | `Receive Window Auto-Tuning: disabled`, `RSS/RSC/Timestamps: disabled`, `Congestion: CTCP`; **1-stream DL = `8.03 Mbps`** vs **4-stream DL = `13.10 Mbps`** | Disabled Auto-Tuning capped single-flow TCP RWIN to 64 KB ($\frac{65{,}536 \times 8}{0.055\text{ s}} \approx 9.5\text{ Mbps}$ mathematical ceiling). |
| **Client Wi-Fi NIC** | `Preferred Band: 2. Prefer 2.4GHz band`, `Roaming Aggressiveness: 1. Lowest`; Link `65–72.2 Mbps` (`802.11n`, 20 MHz 1×1) | Adapter locked onto 2.4 GHz; recent `Event 8003/8002` driver disconnect & failed re-associations. |
| **Hop 1 / Double-NAT Relay** | Hop 1 `10.x.x.x` (locally-administered MAC) → Hop 2 `192.168.100.1` (GPON ONT); Gateway idle ping **`3–58 ms` (avg `31 ms`)**; `1.1.1.1` **`30–84 ms` (avg `55 ms`, `3%` loss)** | Almost 100% of the ~55 ms idle jitter swing originated on Hop 1 (single-radio phone repeater power-save & 2.4 GHz Channel 6 half-duplex relay). |
| **DNS & ISP Interception** | Active gateway DNS uncached **`72.4 ms`** (max `151 ms`); `whoami.ds.akahelp.net` to both `1.1.1.1` & `8.8.8.8` returned identical `[ISP-DNS]` IP | Slow gateway DNS forwarding + transparent ISP UDP/53 hijacking (plain DNS edits cannot reach Cloudflare/Google without DoH). |
| **ONT Hardware Health** | GPON ONT `Memory Usage: 83%`, unused hidden ISP TV SSID enabled; **Optical RX `-19.55 dBm` / TX `2.40 dBm` / `52 °C`** | Fiber physical line was 100% healthy — ruling out ISP line faults. Unused SSID wasted 2.4 GHz airtime & ONT RAM. |

---

## 3. Two Real-World Regressions Caught & Rolled Back by Re-Benchmarking

This audit proved why **"textbook best practices" must always be verified empirically**:

### Regression #1: Switching a Single-Radio Phone Repeater to 5 GHz (MCC Trap)
- **Hypothesis:** Since the local 5 GHz spectrum had `0` competing APs, moving the phone's hotspot to 5 GHz should stop co-channel interference with the 2.4 GHz main ONT.
- **Measured Result (Immediate Failure):**
  - Hop 2 (`192.168.100.1`) jumped from **`6–13 ms`** → **`50–69 ms`**.
  - Idle `1.1.1.1` ping exhibited a periodic `+22 ms` sawtooth wave (`90 → 112 → 135 → 107 → 130 ms`, avg **`116 ms`**).
  - 4-stream Downlink collapsed **-66%** (`13.10` → **`4.48 Mbps`**); Uplink RPM collapsed from `224` → **`66 RPM`** (max `1,798 ms`).
- **Root Cause:** The smartphone's SoC uses a **1×1 single-radio Wi-Fi chip (no Dual-Band Simultaneous hardware)**. Bridging 2.4 GHz uplink + 5 GHz hotspot forced **Multi-Channel Concurrency (MCC)** — retuning the single RF synthesizer back and forth every ~50–100 ms.
- **Action:** Immediately rolled the phone hotspot back to **2.4 GHz (Single-Channel Concurrency)**.

### Regression #2: Moving the Main ONT to "Empty" Channel 11 (Non-Wi-Fi Noise Blindspot)
- **Hypothesis:** After a fresh scan showed a faint neighbor AP on Channel 3 (overlapping Channel 1) and `0` Wi-Fi APs on Channel 11, Channel 11 looked cleanest on paper.
- **Measured Result (Immediate Failure on Hop 2):**
  - While Laptop → Repeater was rock-solid (`3–16 ms`, avg `7 ms`, `-51 dBm`), **Repeater → Main ONT (`192.168.100.1`) stalled to `360–436 ms` and spiked to `3,198 ms` with `10%` packet loss**, crushing uplink to `0.21–3.35 Mbps`.
- **Root Cause:** Wi-Fi beacon scans cannot detect **non-Wi-Fi 2.4 GHz interferers** (Bluetooth/IoT/appliances) or mid-house propagation nulls at 2462 MHz. Additionally, changing the main router's channel temporarily left the phone hotspot stuck on the old channel (CSA desync) until toggled off/on.
- **Action:** Returned main ONT to **Channel 6 (`20 MHz`, `802.11b/g/n`, `TX 100%`)** + toggled phone hotspot off/on for clean re-association. Hop 2 immediately dropped back to **`4–9 ms` (avg `6 ms`, `0%` loss)**.

---

## 4. Final Verified Results (Before vs. After)

| Metric | Before (Baseline) | After (Final Verified) | Delta |
| :--- | :--- | :--- | :--- |
| **TCP Stack (Windows)** | `Auto-Tuning: disabled`, `RSS/RSC/TS: off`, `CTCP` | **`Auto-Tuning: normal`, `RSS/RSC/TS: on`, `CUBIC`** | Fixed 64 KB RWIN cap |
| **Downlink 1-Stream** | `8.03 Mbps` | **`10.24 Mbps`** | **+27.5%** |
| **Downlink 4-Stream** | `13.10 Mbps` | `13.07 Mbps` | At 1×1 repeater ceiling |
| **Ping Gateway (30 pkt, Idle)** | Avg `31 ms` (`3–58 ms`) | **Avg `23 ms` (`3–50 ms`, `0%` loss)** | **-26% latency** |
| **Ping Main ONT (Hop 2)** | `6–13 ms` *(vs `3,198 ms` on Ch 11)* | **`4–9 ms` (avg `6 ms`, `0%` loss)** | **Rock-solid Hop 2** |
| **Ping `1.1.1.1` (30 pkt, Idle)** | Avg `55 ms`, **`3%` loss** | **Avg `51 ms` (Min `29 ms`), `0%` loss** | **0% packet loss** |
| **Idle ICMP Pre-Load (10 pkt)** | Avg `36 ms` (`31–62 ms`), **`20%` loss** | **Avg `31.7 ms` (`29–34 ms`), `0%` loss** | **5 ms spread, 0% loss** |
| **Active DNS Uncached** | `72.4 ms` (Max `151 ms`, ISP-hijacked) | **OS DoH Median `42.5 ms` (Encrypted)** | **-41% median, bypasses hijack** |
| **ONT Unused Hidden SSID** | Enabled (`Memory: 83%`) | Disabled + ONT restarted | Cleaner 2.4 GHz airtime |
| **Real-World App Experience** | Discord + 720p stream spikes to **`5,000 ms`** | **Completely stable, zero disruption** | Empirically resolved |

---

## 5. Identified Hardware Ceiling & Next Upgrade Blueprint

Because the final benchmark proved that **~13 Mbps downlink / ~9 Mbps uplink** and heavy-load bufferbloat are the hard physical limits of a **1×1 single-radio phone repeater** behind a 2.4 GHz ONT (with cabling from the router room blocked by solid walls), the clean hardware upgrade path is:
- Replace the smartphone in the living room with a **Dedicated Dual-Band Simultaneous (DBS) 2×2 MIMO Extender/Router with external antennas and RJ45 LAN ports** (in Range Extender / Client Bridge mode — eliminating Double-NAT and upgrading the wall link from 1×1 to 2×2 MIMO), and run **Cat5e/Cat6 Ethernet** from the living room directly into the bedroom laptop's Gigabit port.
