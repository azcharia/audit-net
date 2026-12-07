# Changelog

All notable changes to `audit-net` are documented in this file.

## [1.0.0] - 2026-12-07

### Added
- **Agent Skill (`skills/audit-net/SKILL.md`)**: Strictly sequential 4-phase Wi-Fi and home network diagnostic workflow with progressive disclosure and mandatory Before-vs-After regression verification.
- **Cross-Platform Phase 4 Benchmark (`skills/audit-net/scripts/net_bench.mjs`)**: Zero-dependency Node.js equivalent of `networkQuality -v` measuring idle HTTP/ICMP latency, 1-stream BDP/RWIN cap, multi-stream downlink/uplink throughput, loaded latency/bufferbloat (RPM), and uncached Cloudflare DoH latency.
- **Windows Phases 1–3 Collector (`skills/audit-net/scripts/audit_windows.ps1`)**: Sequential PowerShell audit with fresh `WlanScan` beacon refresh, Windows Location Services gate detection, ARP locally-administered MAC & Double-NAT Hop 2 isolation, ISP UDP/53 hijacking check (`whoami.ds.akahelp.net`), WLAN disconnect log inspection, and TCP global stack audit.
- **macOS & Linux Phases 1–3 Collector (`skills/audit-net/scripts/audit_unix.sh`)**: Sequential Bash audit supporting `wdutil`/`airport`/`iw`/`nmcli`, `dig` DNS & hijacking probes, and `sysctl` TCP/ECN/L4S checks.
- **Technical References (`skills/audit-net/references/`)**:
  - `diagnostic-patterns.md` (64 KB RWIN math, Double-NAT/MCC sawtooth signatures, non-Wi-Fi interference blindspot, CSA desync, transparent DNS hijacking, bufferbloat paradox, GPON/DOCSIS thresholds).
  - `router-tuning-guide.md` (5/6 GHz & 2.4 GHz radio rules, client NIC tuning, dedicated 2×2 Client Bridge + LAN topology, SQM CAKE/fq_codel).
  - `report-template.md` (standardized Baseline & Before-vs-After report tables).
- **Project Documentation**: `README.md`, `LICENSE` (MIT), `docs/ARCHITECTURE.md`, and anonymized `docs/CASE_STUDY.md`.
