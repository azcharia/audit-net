# Diagnostic Patterns & Root-Cause Signatures

Load this reference when interpreting Phase 1–4 benchmark anomalies, isolating hop-by-hop regressions, or distinguishing real bottlenecks from hardware ceilings.

---

## 1. Windows 64 KB RWIN / BDP Cap (`Auto-Tuning = disabled`)

- **Signature:**
  - `netsh interface tcp show global` reports `Receive Window Auto-Tuning Level : disabled` (often accompanied by `RSS = disabled`, `RSC = disabled`, `RFC 1323 Timestamps = disabled`, and `CongestionProvider = CTCP` left behind by third-party "gaming/network optimizer" tools).
  - Phase 4 shows **`1-stream Downlink` dramatically lower than `4-stream Downlink`** (e.g., `8.0 Mbps` 1-stream vs `13.1+ Mbps` 4-stream on a ~55 ms RTT path).
- **Math:**
  $$\text{Max Single-Stream Throughput} = \frac{\text{RWIN} \times 8}{\text{RTT}} = \frac{65{,}536 \times 8}{0.055\text{ s}} \approx 9.5\text{ Mbps}$$
- **Fix (Windows Admin PowerShell — NOT a placebo tweak):**
  ```powershell
  netsh int tcp set global autotuninglevel=normal
  netsh int tcp set global rss=enabled
  netsh int tcp set global timestamps=enabled
  netsh int tcp set global rsc=enabled
  netsh int tcp set supplemental template=internet congestionprovider=cubic
  ```

---

## 2. Hidden Double-NAT & Phone Hotspot / Single-Radio Repeater

- **Signature:**
  - `tracert` shows **two consecutive private RFC1918 hops** (e.g., Hop 1 `10.x.x.x` → Hop 2 `192.168.100.1`).
  - Hop 1 ARP MAC address has a **locally-administered / randomized bit** (second hex digit is `2`, `6`, `A`, or `E`, e.g., `02-aa-bb-...`).
  - Wi-Fi link rate sits at `65 Mbps` or `72.2 Mbps` (exact 802.11n 1×1 20 MHz MCS 7 long/short GI) with `WPA3-Personal`.
  - Idle ping to Hop 1 oscillates between `3–6 ms` and `35–55 ms` (Android Wi-Fi power-save / beacon sleep cycles), and the swing on `1.1.1.1` matches the swing on Hop 1 almost millisecond-for-millisecond.
- **How to isolate Hop 1 vs Hop 2:**
  - Always ping **Hop 1** and **Hop 2** separately while idle.
  - If Hop 1 is clean (`3–10 ms`) while Hop 2 spikes (`300–3000+ ms`), the fault is strictly between the repeater and the main router (interference, weak signal, or another client saturating the main router) — not the client laptop.

---

## 3. Single-Radio MCC (Multi-Channel Concurrency) Regression Trap

- **Why it happens:**
  - Budget/midrange smartphones (e.g., Snapdragon 680 / 1×1 single-radio chips without Dual-Band Simultaneous hardware) and single-radio repeaters have **only one RF transceiver**.
  - When the upstream router is on **2.4 GHz** and the user switches the repeater/hotspot to **5 GHz** (or when the router changes 2.4 GHz channel while the hotspot stays on the old channel), the single radio must physically retune between two channels every ~50–100 ms.
- **Unmistakable Signature:**
  - Hop 2 (`main router`) jumps immediately from `~6–13 ms` to **`~50–70 ms`**.
  - Idle pings to `1.1.1.1` exhibit a **periodic sawtooth wave** (e.g., `90 → 112 → 135 → 107 → 130 → 101 ms`, climbing ~22 ms per packet before resetting).
  - Throughput collapses by **50–70%** and loaded latency explodes (>1,500 ms).
- **Resolution:**
  - On a **single-radio** repeater/phone hotspot bridging a 2.4 GHz router, **Single-Channel Concurrency (SCC — same band, same channel)** is dramatically faster and ~50 ms lower latency than MCC!
  - Only bridge 2.4 GHz ↔ 5 GHz cross-band on **true Dual-Band Simultaneous (DBS) dual-radio hardware** (dedicated AC1200+ / AX1500+ extenders or routers with two independent radios).
- **Channel Switch Announcement (CSA) Desync:**
  - After changing the main router's channel, a downstream phone hotspot or repeater can remain stuck on the old channel, creating accidental 2.4 GHz Ch X ↔ Ch Y MCC. Always toggle the hotspot/repeater **Off (3 s) → On** after changing the main router's channel, and confirm both APs match channels before re-benchmarking.

---

## 4. Non-Wi-Fi 2.4 GHz Interference Blindspot

- **Why RF scans can mislead:**
  - `netsh wlan` / `iw` / `airport` only detect **802.11 Wi-Fi beacons**. They are completely blind to **non-Wi-Fi 2.4 GHz noise** (Bluetooth speakers/peripherals, microwave ovens, wireless CCTV, baby monitors, cordless phones, Zigbee/IoT) as well as hidden APs near the intermediate room that cannot reach the client room.
- **Signature:**
  - A channel showing "0 competing Wi-Fi APs" in the client room (e.g., Channel 11) causes Hop 2 (`repeater ↔ router`) to suffer multi-second stalls (`300–3,000 ms`), packet loss (`5–15%`), and uplink collapse (`<1 Mbps`), while another channel (e.g., Channel 6) holds Hop 2 rock-solid at `4–9 ms` with `0%` loss.
- **Rule:**
  - Use the Wi-Fi RF scan to pick candidate channels (`1`, `6`, or `11`), then **validate the chosen channel with an idle ping to Hop 2 / main router + a load test**. Never trust a channel purely because it looked empty on a Wi-Fi beacon scan.

---

## 5. Transparent ISP DNS (UDP/53) Hijacking

- **Signature:**
  - Cached DNS lookups to `1.1.1.1` or `8.8.8.8` return in `8–12 ms` even though ICMP ping to `1.1.1.1` takes `30+ ms`.
  - Querying `whoami.ds.akahelp.net` TXT against **both** `1.1.1.1` and `8.8.8.8` returns the exact same ISP-owned IP address.
- **Fix:**
  - Changing plaintext DNS IPs alone is ineffective. Enable **DNS-over-HTTPS (DoH)** (or DoT on the router) for **both** Primary (`1.1.1.1`) and Alternate (`8.8.8.8`) resolvers, and verify via the OS system resolver (`[System.Net.Dns]::GetHostAddresses`).

---

## 6. The TCP-Fix vs. Bufferbloat Paradox

- **Observation:**
  - When a client had a broken 64 KB RWIN cap (`Auto-Tuning = disabled`), TCP was artificially prevented from saturating the router's buffers.
  - Restoring healthy TCP (`Auto-Tuning = normal` + `CUBIC`) increases real-world single-stream speed (+25–100%+), which can push deeper into **unmanaged FIFO queues** on consumer ONTs/repeaters during a synthetic 4-stream stress test, raising loaded latency (`RPM` drops).
- **Correct Interpretation:**
  - Do **not** re-break Windows TCP to mask router bufferbloat.
  - Real bufferbloat remediation requires **SQM (`CAKE` or `fq_codel`)** on a capable router (or removing an undersized 1×1 wireless repeater bottleneck).
- **RPM Reference Bands (Apple `networkQuality` / RFC 9505 scale):**
  - `< 200 RPM` (loaded RTT > 300 ms): **Poor / Severe Bufferbloat** — voice/video calls & gaming lag noticeably during background uploads/downloads.
  - `200 – 600 RPM` (loaded RTT 100–300 ms): **Low / Fair** — manageable for light browsing, vulnerable during heavy uploads.
  - `600 – 1,000 RPM` (loaded RTT 60–100 ms): **Good** — responsive under typical household load.
  - `> 1,000 RPM` (loaded RTT < 60 ms): **High / Excellent** — near-zero latency inflation under full saturation.

---

## 7. Physical Layer (Modem / ONT) Health Thresholds

Always separate ISP physical-line faults from home Wi-Fi faults:

| Access Tech | Metric | Healthy Range | Action Threshold |
| :--- | :--- | :--- | :--- |
| **Fiber GPON ONT** | RX Optical Power | **`-15 dBm` to `-25 dBm`** | `< -27 dBm` (dirty/bent patchcord or OLT/splitter issue — call ISP) or `> -8 dBm` (too hot) |
| | TX Optical Power | `0.5 dBm` to `5.0 dBm` | Out of spec → ONT laser fault |
| | ONT Temperature / RAM | `< 65 °C` / `< 80%` RAM | `> 85%` RAM → disable unused SSIDs & reboot ONT |
| **Cable DOCSIS** | Downstream Power | `-7 dBmV` to `+7 dBmV` (tolerable `±10`) | Outside `±10 dBmV` → splitter/amp/drop fault |
| | Downstream SNR | **`≥ 33 dB`** (QAM256) | `< 30 dB` → line noise / ingress |
| | Upstream Power | `35 dBmV` to `49 dBmV` | `> 51 dBmV` → modem struggling to transmit |
| | Uncorrectable Codewords | `0` (or static) | Rapidly climbing → physical coax/connector fault |
