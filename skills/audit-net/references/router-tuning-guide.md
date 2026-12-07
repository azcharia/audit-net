# Router, ONT, Extender & Topology Tuning Guide

Load this reference when crafting concrete click-by-click recommendations after Phases 1–4 complete and the user provides their router/ONT model or Wireless Settings screenshot.

---

## 1. Wi-Fi Radio Settings (Evidence-Backed Only)

### 5 GHz & 6 GHz Bands (Primary High-Speed Bands)
- **Channel Width:**
  - **5 GHz:** Use **`80 MHz`** as the default sweet spot (high throughput, avoids DFS radar drops). Only unlock **`160 MHz`** if the router and clients support it and local RF scan confirms clean spectrum without frequent DFS radar evacuations.
  - **6 GHz (Wi-Fi 6E / 7):** `160 MHz` or `320 MHz` where clean.
- **Channels (5 GHz):**
  - Prefer **non-DFS channels** (`36–48` or `149–161`) first so radar detection never forces sudden disconnects. Pick whichever 80 MHz block has the fewest competing APs in the Phase 1 RF scan.
- **Modern Features:**
  - Enable **Wi-Fi 6 (802.11ax)**, **OFDMA**, and **WMM (Wi-Fi Multimedia / QoS)** — disabling WMM caps 802.11n/ac/ax links back to legacy 54 Mbps!
  - Encryption: **WPA2-AES (CCMP)** or **WPA3-Personal (SAE)** only. Never leave `TKIP` or `TKIP+AES` enabled (TKIP breaks 802.11n/ac rates).
- **Band Steering / Smart Connect:**
  - Disable Band Steering and **split 2.4 GHz and 5 GHz into separate SSIDs** whenever clients cling to 2.4 GHz or suffer drop/roam instability.

### 2.4 GHz Band (Range & Legacy Devices)
- **Channel Width:** Lock to **`20 MHz`** (40 MHz on 2.4 GHz overlaps neighboring channels and worsens jitter in almost all residential areas; only experiment with 40 MHz if the entire 2.4 GHz band is verified empty and Hop 2 ping remains clean).
- **Channels:** Strictly **`1`, `6`, or `11` only** (non-overlapping). Never select intermediate channels (`2–5`, `7–10`) which cause adjacent-channel interference rather than clean CSMA/CA sharing.
- **Mode:** Prefer `802.11b/g/n` on older ISP ONTs (e.g., 2015–2018 Huawei/ZTE firmware where `802.11n`-only can occasionally exhibit compatibility/rate-drop bugs with some mobile clients), or `802.11g/n` on modern routers if no 802.11b devices exist.
- **Airtime Hygiene:**
  - Disable unused **Guest SSIDs** and hidden ISP/IPTV SSIDs (e.g., unused `usee` / ISP hotspot SSIDs) — each extra SSID broadcasts management beacons at low basic rates every 100 ms, wasting 2.4 GHz airtime and ONT memory.

---

## 2. Client Adapter Tuning (Windows / Intel / Realtek / MediaTek)

Only change settings shown to be misconfigured in Phase 1 / Phase 3:
- **Preferred Band:** Set to **`Prefer 5GHz band`** (or `No Preference` when SSIDs are split) — never leave locked on `Prefer 2.4GHz band`.
- **Channel Width (5 GHz):** `Auto` (allows 80/160 MHz).
- **Roaming Aggressiveness:** `3. Medium` (default; `1. Lowest` causes sticky-client issues when moving between rooms).
- **DNS + DoH (Windows 11):** Set **both** Preferred (`1.1.1.1`) and Alternate (`8.8.8.8`) to `DNS over HTTPS: On (automatic template)` whenever Phase 3 detects transparent ISP UDP/53 hijacking. Remember that Windows stores DNS per-interface — configure it on **Ethernet** as well if switching from Wi-Fi to LAN!

---

## 3. Topology Upgrades When Cabling From the Main Router Is Impossible

Rank physical topology options honestly by cost, feasibility, and real-world impact:

1. **Best Overall (Zero Wireless Bottleneck):**
   - Run **Cat5e/Cat6 Ethernet** from the main router/ONT to the target room (or to a **Dual-Band 5 GHz Wi-Fi 6 Access Point** in the hallway/living room). Eliminates Double-NAT, single-radio halving, and wall attenuation.
2. **Best No-Drill Option (Walls Block Cabling From Main Router, Can Cable From Midpoint Room):**
   - Replace any single-radio phone hotspot / 1×1 repeater with a **Dedicated Dual-Band Simultaneous (DBS) 2×2 MIMO Extender or Router with External Antennas + LAN Port** in the midpoint room (e.g., living room) → run **Ethernet cable from the extender directly into the bedroom PC/laptop**.
   - **Why it works:**
     - Upgrades the wall-penetrating uplink from 1×1 phone antenna (`65–72 Mbps` PHY + Android power-save jitter) to **2×2 MIMO external antennas (`144–300 Mbps` PHY, zero sleep jitter)**.
     - Eliminates the **50% half-duplex wireless relay penalty** because the second leg is full-duplex wired Ethernet (`<1 ms`, `0%` loss).
     - Running in **Range Extender / Client Bridge / High Speed Mode** eliminates **Double-NAT** (client receives IP directly from the main router).
     - Turn off 2.4 GHz rebroadcast on the extender (broadcast **5 GHz only** for nearby phones + **LAN** to the bedroom) so 100% of 2.4 GHz airtime serves the main-router uplink.
   - **Minimum Buying Specs:** Dual-Band AC1200+ (separate 2.4 GHz & 5 GHz radios), 2×2 MIMO on 2.4 GHz, external antennas, RJ45 LAN port, Range Extender / Client Bridge mode (e.g., TP-Link RE305/RE315, Archer C64/C6, Mercusys MR30G, Xiaomi AX3000T).
3. **Conditional Alternative — Powerline (HomePlug AV2 / PLC):**
   - Works only if both rooms share the same electrical phase/breaker without heavy inverter/AC line noise. Less predictable than a 2×2 DBS wireless bridge + LAN in older residential wiring.

---

## 4. Solving Bufferbloat (SQM)

- Consumer ISP ONTs rarely implement true Smart Queue Management.
- To lift loaded responsiveness from `<300 RPM` to **`>800–1,500+ RPM`**:
  - Place a router supporting **SQM (`CAKE` with `piece_of_cake.qos` or `layer_cake.qos`, or `fq_codel`)** — such as OpenWrt (e.g., Xiaomi AX3000T, Cudy WR3000, TP-Link Archer C6 v3/v4, NanoPi/x86), AsusWRT-Merlin, MikroTik (Cake queue), or UniFi — directly in front of the ISP ONT (ideally ONT in Bridge Mode, or DMZ).
  - Shape **Ingress (Downlink)** and **Egress (Uplink)** to **~85–92%** of measured stable line throughput, then re-run `net_bench.mjs` / `networkQuality -v` and tune until loaded latency stays within `+10–25 ms` of idle.
