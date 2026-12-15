# 08 — Cellular Networking, 464XLAT & AN8855 Switch

## 1. Dynamic Cellular Interfaces & Carrier Behavior

- MediaTek T750 exposes 21 Cross-Core Modem Network Interfaces (`ccmni0`–`ccmni20`).
- **Never hardcode `ccmni1` or `ccmni3`:** different SIM slots and carrier PDNs activate different indices dynamically. All toolkit scripts scan `ccmni0..ccmni20` for `scope global` addresses.
- **Physical USIM vs Embedded eSIM:** Controlled via `AT+ESIMMAP=1` (physical USIM) or `AT+ESIMMAP=2` (eSIM), configurable persistently in `/etc/universal_cpe.conf` (`USE_USIM=auto|1|0`).

---

## 2. IPv4 + IPv6 Dual-Stack Routing & `464XLAT`

Carriers vary:
- **Native Dual-Stack PDN:** Assigns both global IPv4 and `/64` IPv6 directly to `ccmni*`.
- **IPv6-Only PDN (e.g., Reliance Jio 5G SA / LTE):** Assigns only global IPv6 on `ccmni*` (`#cm: Doesn't get any IPv4`). IPv4 requires **464XLAT (`nat46` + `464-clatd`)**:
  1. `scripts/device/clat_hotplug.sh` activates `/sbin/464xlatcfg 464-clatd <ACT_IF> 64:ff9b::/96 192.0.0.1` whenever native IPv4 default route is absent.
  2. Installs the critical `table prelocal` rule (`from all to <CLAT_IP6> lookup prelocal pref 0`) above `lookup local pref 1` so returning translated packets are delivered to `464-clatd` rather than dropped on `lo`.
  3. Re-aligns LAN `br0` `<prefix>::/64` route and `/etc/radvd.conf` (with clean `AdvPreferredLifetime 0` deprecation for rotated `/64` prefixes).
  4. Applies `MASQUERADE`, `464-clatd <-> ccmni+` `ip6tables FORWARD` acceptance, MTU `1360`, and TCP MSS clamping (`--set-mss 1320` for IPv4; `--clamp-mss-to-pmtu` for IPv6).

---

## 3. Airoha AN8855 Switch & VLAN Protection

Verified live `swconfig dev switch0` / `switch an8855` behavior:
- **VLAN 1** untagged ports `0 1 5` carries normal untagged LAN Ethernet (`br0`).
- **Never execute destructive upstream `mstc_switch.sh`** (`vlan destroy 0-4095`).
- Always inspect read-only with `scripts/device/mstc_switch_inspect.sh`.
- `universal_cpe_unlock.sh` & `odu_watchdog.sh` conditionally disable `switch an8855 acl set en 0` and port `0..4` Ingress/Egress CIR rate limits (`CIR 0 CBS 0`) **only when enabled**, preventing Port 0 link flaps.

---

## 4. Direct PC vs Downstream Router Modes

| Mode | Topology | Configuration Notes |
|---|---|---|
| **Router Mode (Double NAT)** | `ODU LAN -> Router WAN` | Downstream router WAN uses standard **untagged DHCP** (no VLAN 1 tagging). Ensure downstream router LAN subnet is **NOT `192.168.0.0/24`** (use `192.168.8.1/24` or `192.168.1.1/24`). |
| **Access Point Mode** | `ODU LAN -> Router LAN` | Disable downstream router DHCP/RA; ODU assigns `192.168.0.100–.249` DHCPv4 + SLAAC IPv6 directly to Wi-Fi/LAN clients. |
