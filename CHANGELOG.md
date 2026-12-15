# Changelog

## [1.0.0] - 2026-12-15

### Added
- Standalone Python 3 standard-library CLI (`odu.py` + `src/`) supporting `doctor`, `discover`, `backup`, `unlock`, `deploy`, `configure`, `verify`, `diagnostics`, and `rollback` with dry-run-by-default mutation protection and SHA-256 backup manifests.
- Windows (`airtel_AOD4101ZY.bat` automatic end-to-end installer, `START.bat`, `install.ps1`, `scripts/windows/check_env.ps1`) and Linux/macOS (`install.sh`, `scripts/linux/check_env.sh`) launchers.
- Sanitized, OpenWrt 21.02.7-adapted runtime scripts (`universal_cpe_unlock.sh`, `odu_watchdog.sh`, `clat_hotplug.sh`, `modem_reconnect.sh`, `update_cellular_status.sh`, `mstc_switch_inspect.sh`, `verify_odu.sh`, `web_ports_setup.sh`, `set_led.sh`, `signal`).
- Complete LuCI status & modem management package (`18_cpu.js`, `27_temperature.js`, `35_cellular.js`, `bandmanager.js`, `celllock.js`, `sms.js`, optional `voip.js`, RPCD ACLs, and `Modem` menu definitions).
- Persistent AT-serialized SMS Gateway (`odu-smsd`, `pdu.lua`, `db.lua`, `api.lua`, `odu-smsd.init`) with multi-storage (`SM` + `ME`) polling, GSM-7 / UCS-2 / multipart UDH reassembly, and automatic post-reboot IMS cycling.
- Optional LAN-only Asterisk PJSIP PBX setup (`setup_voip_pbx.sh`, `asterisk.init`) and clean Kotlin Material 3 Android client source (`android/ODU_Phone/`).
- Hardware voice audit documentation (`docs/13-cellular-voice-limitations.md`) proving cellular PSTN voice is NOT AVAILABLE on the verified RG500L-ARS/NR7002 configuration.
- Automated unit & integration tests (`tests/`), diagnostic secret redactor & public-repo secret scanner (`src/security/redactor.py`), and GitHub Actions CI workflow (`.github/workflows/ci.yml`).
