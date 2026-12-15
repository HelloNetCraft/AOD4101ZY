# 10 — ACS Management & Vendor Daemon Safety

## Critical Hardware Watchdog Rule

> **NEVER disable, delete, or `chmod 000` `/usr/sbin/cm`, `/usr/bin/ztr69`, or `/usr/bin/hachi`.**

Live testing on `AOD4101ZYR` established that `/usr/bin/hachi` supervises vendor processes (`/usr/sbin/cm`, `/usr/bin/ztr69`, and `mini_httpd1`). Disabling `/usr/sbin/cm` or `/usr/bin/ztr69` causes `/usr/bin/hachi` to trigger unexpected **device reboots**.

---

## Safe Non-Disruptive ACS / TR-069 Blocking

Instead of killing `ztr69` or `cm`, the toolkit isolates TR-069/ACS traffic at the DNS and firewall layers while preserving local device stability:

1. **Firewall Filtering (`/etc/firewall.user` + `universal_cpe_unlock.sh`):**
   - Drops inbound TCP `7547` (TR-069 CWMP) on cellular WAN interfaces (`ccmni+`, `464-clatd`).
   - Drops outbound TCP `7547` (`iptables -I OUTPUT 1 -p tcp --dport 7547 -j DROP` / `ip6tables`).
   - Also drops WAN ingress on `22`, `23`, `80`, `443`, `5555`, `8443`, `17171`, `17172`.
2. **DNS Sinkholes (`dnsmasq`):**
   - Resolves known carrier ACS/GRE management hostnames locally to `127.0.0.1` / `::1`:
     - `testacs.airtelbroadband.in`
     - `verne.corteca.airtelbroadband.in`
     - `gre.fwabng.airtelbroadband.in`
3. **Diagnostic Check:**
   ```sh
   python odu.py verify
   ```
   Confirms `cm_executable=true`, `ztr69_executable=true`, `hachi_executable=true`, `tr069_blocked_fw=true`, and active sinkhole entries.
