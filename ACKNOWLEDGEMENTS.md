# Acknowledgements & Attribution

We gratefully acknowledge the researchers, maintainers, and open-source communities whose work made this project possible. Each contribution is categorized by **actual relationship** rather than assumed authorship.

---

## 1. Upstream Hardware & Customisation Research References

| Source | Relationship | Contribution & Adaptation Scope |
|---|---|---|
| **[dc-voltage/airtel-zyxel-4101-unlock](https://github.com/dc-voltage/airtel-zyxel-4101-unlock)** (and contributor **[BlueNecko](https://github.com/BlueNecko)**) | Technical inspiration & documented architectural concepts (commit `f5ed35c`) | Pioneered Airtel Zyxel NR7002 / F4101 unlock research: MediaTek `AT+EPBSEH` band masks (n78 filter bypass), `nat46` `table prelocal` inbound routing discovery, AN8855 switch L2 ACL bypass, and `universal-cpe` / `odu_watchdog` / `clat_hotplug` layout concepts. Re-implemented cleanly here for OpenWrt 21.02.7 with sequential AT serialization, dynamic `ccmni*` scanning, no-comma `AT+EPBSEH`, idempotent `iptables -C` rules, read-only AN8855 switch inspection (`mstc_switch_inspect.sh` instead of destructive VLAN wipe), and vendor `cm`/`ztr69` preservation. |
| **[gpkumaran/aod311nk-ipa-offload](https://github.com/gpkumaran/aod311nk-ipa-offload)** | Background cellular IPA-offload & CPE networking reference | Provided high-level background reference on MediaTek CPE cellular data path / IPA-offload behavior during initial research. **Zero code or binaries from AOD311NK were copied** into `AOD4101ZY`, as hardware/board/firmware targets differ. |

---

## 2. Independently Developed Components in This Repository

The following components were authored directly for the **AOD4101ZY** project:

- `odu.py`, `src/*`, `START.bat`, `install.ps1`, `install.sh` — Pure Python 3 stdlib automation CLI, safety preflight/discovery/identity gating, SHA-256 backup/rollback, diagnostic secret redactor, and unit/integration test suite.
- `scripts/device/sms_gateway/*` (`odu-smsd`, `pdu.lua`, `db.lua`, `api.lua`, `odu-smsd.init`) & `scripts/device/luci/sms.js` — Persistent AT-serialized multi-storage (`SM`+`ME`) SMS Gateway daemon, GSM-7/UCS-2/multipart UDH PDU codec, SQLite store, and authenticated LAN HTTP API.
- `scripts/device/modem_reconnect.sh` & upgraded `scripts/device/luci/{bandmanager,celllock}.js` — Sequential `AT+EMMCHLCK` RAT-7/11/2 Cell Lock, ARFCN-anchored `parseServingCells` (`PCC`+`SCC`), and fast PDN/CLAT reconnect.
- `scripts/device/setup_voip_pbx.sh`, `scripts/device/luci/voip.js`, and `android/ODU_Phone/` — Optional LAN Asterisk PJSIP local calling setup and Material 3 Android Kotlin client.
- `docs/*` — Full NR7002/AOD4101ZYR hardware/software documentation, hardware voice limitation proof, and troubleshooting guides.

---

## 3. Open-Source & Ecosystem Foundations

- **OpenWrt Project** — Router Linux distribution (`21.02.7`), `procd`, UCI, `netifd`, `uhttpd`, `rpcd`, `fw3`, `nat46`/`464xlat`, and LuCI UI framework.
- **Linux Kernel & MediaTek SoC Maintainers** — Kernel `5.4.238` and CCCI/ethernet infrastructure.
- **Asterisk Project** & **Belledonne Communications (`linphone-sdk-android`)** — Optional LAN SIP/RTP server and Android PJSIP/SIP audio stack.
- **SQLite (`libsqlite3`)**, **Lua 5.1**, **LuaSocket**, and **Dropbear SSH**.
