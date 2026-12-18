# Changelog

## [1.0.1] - 2026-12-18

### Fixed
- **LAN Internet Blocked While ODU Connected (`GRE_FORWARD` / `greTool` + Native Dual-Stack IPv6):** Stopped invoking `greTool whitelist reset` (which added `-A GRE_FORWARD -i br+ -o ccmni+ -j DROP` in IPv4/IPv6), unhooked/flushed `GRE_FORWARD`, moved `br0 <-> ccmni+` `ACCEPT` rules to the top of `FORWARD`, pruned stale `@ccmni*` DNS entries, and fixed `clat_hotplug.sh` so `sync_lan_v6` always updates `br0` and `/etc/radvd.conf` even when `/proc/net/nat46/control` exists alongside native IPv4.
- **LuCI `No valid theme found` / `opkg` Rejection Fallback:** Added direct SHA-256-verified `./data.tar.gz` extraction for OpenWrt `21.02.7` LuCI & `libubus20210630` packages when vendor `/usr/lib/opkg/status` rejects `opkg install`, while preserving vendor libraries.
- **Plug-and-Play Physical SIM Default (`USE_USIM=1`) & Single-File Installer:** Updated `airtel_AOD4101ZY_standalone.bat` to configure plug-and-play physical SIM mode (`USE_USIM=1`) even before a SIM is inserted.

## [1.0.0] - 2026-12-15

### Added
- Standalone Python 3 standard-library CLI (`odu.py` + `src/`) supporting `doctor`, `discover`, `backup`, `unlock`, `deploy`, `configure`, `verify`, `diagnostics`, and `rollback` with dry-run-by-default mutation protection and SHA-256 backup manifests.
- Windows (`airtel_AOD4101ZY.bat` automatic end-to-end installer, `START.bat`, `install.ps1`, `scripts/windows/check_env.ps1`) and Linux/macOS (`install.sh`, `scripts/linux/check_env.sh`) launchers.
- Sanitized, OpenWrt 21.02.7-adapted runtime scripts (`universal_cpe_unlock.sh`, `odu_watchdog.sh`, `clat_hotplug.sh`, `modem_reconnect.sh`, `update_cellular_status.sh`, `mstc_switch_inspect.sh`, `verify_odu.sh`, `web_ports_setup.sh`, `set_led.sh`, `signal`).
- Complete LuCI status & modem management package (`18_cpu.js`, `27_temperature.js`, `35_cellular.js`, `bandmanager.js`, `celllock.js`, `sms.js`, RPCD ACLs, and `Modem` menu definitions).
- Persistent AT-serialized SMS Gateway (`odu-smsd`, `pdu.lua`, `db.lua`, `api.lua`, `odu-smsd.init`) with multi-storage (`SM` + `ME`) polling, GSM-7 / UCS-2 / multipart UDH reassembly, and automatic post-reboot IMS cycling.
- Automated unit & integration tests (`tests/`), diagnostic secret redactor & public-repo secret scanner (`src/security/redactor.py`), and GitHub Actions CI workflow (`.github/workflows/ci.yml`).
