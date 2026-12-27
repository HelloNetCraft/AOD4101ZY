# 14 — Troubleshooting Guide

## Common Issues & Verified Fixes

### 1. `odu.py unlock` fails with WebUI authentication error
- Wait 5 minutes if 3 wrong attempts triggered stock `login.cgi` lockout (`id_Auth_LockTime=300`).
- Confirm you passed `--https` if HTTP `:80` redirects to HTTPS `:443` on your stock firmware.
- Verify no other browser tab is holding an active `admin` stock WebUI session (`COOKIE_SESSION_KEY`).

### 2. IPv6 works on LAN clients, but IPv4 has no internet
- Confirm `464-clatd` is UP (`ip addr show dev 464-clatd` should include `192.0.0.1/32` on IPv6-only SIMs like Jio).
- Run `/usr/bin/clat_hotplug.sh` over SSH and verify `ip -6 route show table prelocal` routes `<CLAT_IP6>` to `dev 464-clatd`.
- Verify `ip6tables -S FORWARD` allows traffic between `464-clatd` and `ccmni+`.

### 3. Connected PC shows no internet or browsing stalls on TLS sites
- Ensure TCP MSS clamping (`1320` for IPv4; `clamp-mss-to-pmtu` for IPv6) and `464-clatd` MTU `1360` are active (`verify_odu.sh` checks `mangle` chains).
- Confirm `dnsmasq` has upstream resolvers (`1.1.1.1`, `8.8.8.8`, `2606:4700:4700::1111`) and `no-resolv`.

### 4. Downstream Router (TP-Link / GL.iNet / etc.) reports "No Internet Access"
- **TP-Link Subnet Conflict (most common):** Most TP-Link routers default to LAN IP `192.168.0.1/24` — identical to the ODU's `192.168.0.1/24`! If TP-Link gets a `192.168.0.x` WAN IP, it disables WAN routing (`No Internet Access`). Change the TP-Link's own LAN IP to `192.168.1.1` or `192.168.8.1` (or switch it to AP Mode).
- **IPv4-Only Downstream Routers (GL.iNet & TP-Link):** Unlike OpenWrt routers (which enable IPv6 `wan6` by default), GL.iNet and TP-Link keep WAN IPv6 disabled by default and mark the link as offline if IPv4 DHCP (`udhcpd`), IPv4 DNS (`192.168.0.1:53` via `dnsmasq.conf`), or IPv4 `464-clatd` / `GRE_FORWARD` breaks. The latest `universal_cpe_unlock.sh` & `.exe`/`.bat` installers automatically harden `/etc/dnsmasq.conf`, keep `udhcpd` active with `dhcp.lan.ignore='1'` on UCI `dnsmasq`, set `localservice='0'`, and persist full `GRE_FORWARD` + `464-clatd` + `TCPMSS` rules inside `/etc/firewall.user`.
- Keep downstream router WAN port set to **untagged DHCP** (no VLAN tagging).
- Check `switch an8855 acl get en` returns `Disable`.

### 5. LuCI shows `API error: HTTP 401` on `Modem -> SMS Gateway`
- Log out of LuCI and log back in so `rpcd` issues a fresh session ID covering `/usr/share/rpcd/acl.d/luci-app-odu-sms.json`.
- Verify `uci get uhttpd.main.error_page` returns `/cgi-bin/api`.

### 6. Incoming SMS not appearing in Inbox
- Run `logread -e odu-smsd` and inspect `/tmp/odu_sms_status.json`.
- Confirm `ims_registered` is `true` for SMSoIP carriers; `odu-smsd` automatically cycles `mipc_wan_cli --ims_set_config 0 -> 1` if `+CIREG?` remains unregistered after boot.

### 7. Cell Lock locked onto a cell with no data
- On MediaTek T750, `AT+EMMCHLCK` requires RAT codes `7` (LTE), `11` (NR), or `2` (UMTS), followed by `AT+CFUN=4 -> AT+CFUN=1` and `/usr/bin/modem_reconnect.sh`.
- To clear cell lock over SSH: `mipc_wan_cli --at_cmd='AT+EMMCHLCK=0' && /usr/bin/modem_reconnect.sh`.

### 8. LuCI shows `No valid theme found` or `/ubus` returns `404`
- Some stock vendor firmware builds lack `libc` in `/usr/lib/opkg/status` and ship an older `/lib/libubus.so.20210603`, causing `opkg install` to fail and leaving `luci-theme-bootstrap`, `uhttpd-mod-ubus`, and `uhttpd-mod-lua` missing.
- Both `airtel_AOD4101ZY_standalone.bat` and `odu.py deploy --apply` automatically handle this by extracting `./data.tar.gz` from SHA-256-verified OpenWrt `21.02.7` packages (without overwriting vendor `/lib/libubus.so.20210603` or `/lib/libustream-ssl.so`) and re-running LuCI setup.
- If you see this after an interrupted install, make sure your PC has temporary internet access (Wi-Fi/hotspot) and run `airtel_AOD4101ZY_standalone.bat` or `python odu.py deploy --apply` again.

### 9. ODU shows connected cellular IP, but PC or connected router has no internet
- **Cause:** Vendor `greTool whitelist reset` (also triggered by `/usr/script/eth_detect.sh` on link events) inserts `-A GRE_FORWARD -i br+ -o ccmni+ -j DROP` above `FORWARD`'s `ACCEPT` rules on both IPv4 and IPv6. On native-IPv4 carriers (when `/proc/net/nat46/control` exists but `464-clatd` is unused), older `clat_hotplug.sh` also skipped `sync_lan_v6`, leaving `/etc/radvd.conf` and `br0` with an expired `/64` prefix.
- **Fix (included automatically):** [clat_hotplug.sh](../scripts/device/network/clat_hotplug.sh), [universal_cpe_unlock.sh](../scripts/device/core/universal_cpe_unlock.sh), and [odu_watchdog.sh](../scripts/device/core/odu_watchdog.sh) flush and unhook `GRE_FORWARD`, keep `br0 <-> ccmni+` `ACCEPT` rules at the top of `FORWARD`, prune stale `@ccmni*` DNS servers, and always run `sync_lan_v6` whenever a global cellular IPv6 prefix is present.
