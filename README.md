# AOD4101ZY — Airtel Zyxel NR7002 / AOD4101ZYR Customisation & OpenWrt Toolkit

[![CI](https://github.com/HelloNetCraft/AOD4101ZY/actions/workflows/ci.yml/badge.svg)](https://github.com/HelloNetCraft/AOD4101ZY/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![OpenWrt 21.02.7](https://img.shields.io/badge/OpenWrt-21.02.7-00B5E2.svg)](docs/06-openwrt-setup.md)
[![Hardware: NR7002 / F4101](https://img.shields.io/badge/Target-NR7002%20%2F%20AOD4101ZYR-orange.svg)](docs/01-hardware-compatibility.md)

Safe, automated OpenWrt management, universal SIM/cellular customisation, dual-stack 464XLAT routing, custom LuCI modem UI, persistent SIM **SMS Gateway**, and optional **LAN VoIP** toolkit for the **Airtel Zyxel NR7002 / AOD4101ZYR (MitraStar F4101)** 5G ODU.

---

## 1. Purpose

This project consolidates verified reverse-engineering findings and production scripts into a single **Python 3 standard-library CLI (`odu.py`)** and documented guide series that:

- Enable LAN-only SSH safely without removing critical vendor supervision daemons (`cm`, `ztr69`, `hachi`).
- Create verified local backups (`.tar.gz` + SHA-256 manifests) before touching device configuration.
- Preserve stock dual-boot/Airtel HTTPS access (`:8443`) while serving full OpenWrt LuCI (`:80` / `:443`).
- Deliver plug-and-play IPv4 + IPv6 connectivity (`464-clatd` / NAT46 + SLAAC + DHCPv4 + downstream router support).
- Add real hardware CPU/Thermal/5G widgets, MediaTek Band Manager (`AT+EPBSEH`), Cell Lock (`AT+EMMCHLCK`), and physical SIM **SMS Gateway** (`odu-smsd`).

---

## 2. Supported Hardware (Exact Verified Profile)

| Component | Verified Target |
|---|---|
| Commercial / Vendor Model | **Airtel Zyxel NR7002** / **AOD4101ZYR** (`AOD4101ZYR_1.5`) |
| Board / OEM Platform | **MitraStar F4101** |
| Application SoC | **MediaTek MT6890 / T750** (`aarch64`, Quad-Core Cortex-A55) |
| Cellular Baseband | **Quectel RG500L-ARS** (CCCI `/dev/ttyCMIPC0..20`, `mipc_wan_cli`) |
| Ethernet Switch | **Airoha AN8855** (`2.5GbE` PoE port -> `eth0` -> `br0`) |
| Operating System | **OpenWrt 21.02.7** (`r16847-f8282da11e`), Linux Kernel **`5.4.238`** |
| LAN Gateway / SSH | `192.168.0.1/24` · Dropbear TCP `22` (LAN-only) |

> **Compatibility Warning:** Do **NOT** use this toolkit on other ODU models (`RMDU`/`JRDU4311`, `JODU51741`, `JODU52041`, `AOD311NK`) or untested board revisions. `odu.py discover` and `odu.py deploy` automatically abort if architecture (`aarch64`), CCCI (`/dev/ttyCMIPC0`), or `mipc_wan_cli` identity checks fail. See [Hardware Compatibility](docs/01-hardware-compatibility.md).

---

## 3. Feature & Test Matrix

| Feature | Capability Status | Test Classification | Documentation |
|---|---|---|---|
| Stock WebUI LAN SSH Unlock (`RemMagSSH.cgi`) | Working (LAN-only Dropbear) | **VERIFIED ON HARDWARE** | [04-ssh-unlock.md](docs/04-ssh-unlock.md) |
| Timestamped Backup + SHA-256 Manifest + Rollback | Working (`.tar.gz` + `manifest.json`) | **VERIFIED ON HARDWARE** *(Rollback: Software Tests)* | [05-backup-and-recovery.md](docs/05-backup-and-recovery.md) |
| Dual-Stack Cellular WAN + `464XLAT` + Downstream Router | Working (dynamic `ccmni*` + `464-clatd` + `radvd`/`udhcpd`) | **VERIFIED ON HARDWARE** | [08-network-and-cellular.md](docs/08-network-and-cellular.md) |
| Non-Destructive ACS Block (`cm`/`ztr69`/`hachi` kept) | Working (`7547` DROP + DNS sinkholes) | **VERIFIED ON HARDWARE** | [10-acs-management.md](docs/10-acs-management.md) |
| Read-Only AN8855 Inspection & ACL/QoS Uncap | Working (`mstc_switch_inspect.sh`) | **VERIFIED ON HARDWARE** | [08-network-and-cellular.md](docs/08-network-and-cellular.md) |
| OpenWrt LuCI (`:80`/`:443`) + Airtel UI (`:8443`) | Working (`uhttpd` + `mini_httpd2` split) | **VERIFIED ON HARDWARE** | [09-luci-interface.md](docs/09-luci-interface.md) |
| Custom Band Manager (`AT+EPBSEH`) & Cell Lock (`AT+EMMCHLCK`) | Working (RAT `7`/`11`/`2` + auto-reconnect) | **VERIFIED ON HARDWARE** | [09-luci-interface.md](docs/09-luci-interface.md) |
| Physical SIM SMS Gateway (`odu-smsd` + SQLite + LuCI + API) | Working (GSM-7, UCS-2, Multipart send/receive) | **VERIFIED ON HARDWARE** | [11-sms-gateway.md](docs/11-sms-gateway.md) |
| Optional Local LAN VoIP PBX (`Asterisk 18.15.1` + `ODU Phone`) | Working for LAN SIP (`1001`/`1002`/`1003`/`600`/`601`) | **VERIFIED ON HARDWARE** *(when enabled)* | [12-lan-voip.md](docs/12-lan-voip.md) |
| **Cellular PSTN / VoLTE Voice Calling** | **NOT AVAILABLE** (No ALSA/PCM audio path, `+CAVIMS: 0`) | **UNSUPPORTED (PROVEN ON HARDWARE)** | [13-cellular-voice-limitations.md](docs/13-cellular-voice-limitations.md) |

---

## 4. Quick Start (Windows & Linux)

**Prerequisites:** Python **3.8+** (`stdlib` only — no `pip install` needed), OpenSSH (`ssh`), and Ethernet connected to the ODU LAN (`192.168.0.1`).

- **Windows (Fully Automatic One-Click / Single Command):** Double-click **[airtel_AOD4101ZY.bat](airtel_AOD4101ZY.bat)** (or run `airtel_AOD4101ZY.bat --yes` in Command Prompt/PowerShell) to automatically check host tools, unlock LAN SSH if closed, verify hardware identity, take a SHA-256 backup, deploy OpenWrt scripts + LuCI + SMS Gateway, and verify connectivity.
  - Interactive menu launcher: [START.bat](START.bat) or `.\install.ps1`
- **Linux / macOS:**
  ```sh
  ./install.sh doctor
  ```

---

## 5. Automated CLI Workflow (`odu.py`)

```sh
# 1. Host & network preflight check (read-only)
python odu.py doctor

# 2. If SSH port 22 is closed on stock firmware: preview then enable LAN SSH
python odu.py unlock
python odu.py unlock --apply

# 3. Validate exact NR7002 / AOD4101ZYR hardware & firmware identity
python odu.py discover

# 4. Create mandatory local backup + SHA-256 manifest in ./backups/
python odu.py backup

# 5. Preview deployment (dry-run default), then apply (SMS + LuCI + Network)
python odu.py deploy
python odu.py deploy --apply
# (Optional: include local LAN Asterisk VoIP PBX: python odu.py deploy --with-voip --apply)

# 6. Verify live services, dual-stack routes, ACS lockdown, LuCI & SMS API
python odu.py verify

# 7. Export redacted diagnostic bundle to ./diagnostics/
python odu.py diagnostics
```

Full walkthrough: [docs/07-automatic-installation.md](docs/07-automatic-installation.md).

---

## 6. SMS Gateway Capability

- Background `procd` daemon (`/usr/bin/odu-smsd`) communicates with `/dev/adb_atci_socket` under `/var/run/modem_at.lock` (shared safely with wrapped `/usr/bin/mipc_wan_cli`).
- Polls both `"SM"` and `"ME"` storages, auto-reassembles concatenated multipart PDUs, cycles IMS registration (`AT+CIREG?` / `--ims_set_config`) on Jio 5G SA after reboot, stores messages in `/etc/odu_sms/sms.db`, and exposes LAN-only authenticated REST API `/api/sms/*` + LuCI **Modem -> SMS Gateway**.
- Details: [docs/11-sms-gateway.md](docs/11-sms-gateway.md).

---

## 7. Optional LAN VoIP Phone (`Asterisk 18` + `ODU Phone` App)

- Local LAN-only SIP PBX (`192.168.0.1:5060`, extensions `1001`, `1002`, `1003`, Echo `600`, Tone `601`) deployable via `--with-voip`.
- Includes clean Kotlin Material 3 Android Studio project in [android/ODU_Phone/](android/ODU_Phone/).
- Details: [docs/12-lan-voip.md](docs/12-lan-voip.md).

---

## 8. Cellular Voice Limitations (**NOT AVAILABLE**)

Extensive hardware, kernel, device-tree, CCCI, and modem-firmware testing confirmed that **cellular PSTN/VoLTE calling through the ODU SIM is NOT AVAILABLE** on this configuration (`RG500LARSAAR06A05G4G_OCPU_BNX_20260204_01.200.01.200`):

- `+CAVIMS: 0` persists across SIM/IMS toggles (`DATA_ONLY.mcfota`).
- Kernel `# CONFIG_SOUND is not set` (no ALSA `/dev/snd`), no audio pinmux in DTB, unbound `mt6880-afe-pcm`, uninitialized `/dev/ccci_raw_audio`, and compiled-out MIPC voice CLI commands.
- Local LAN SIP calls (`1001`–`1003`) are **strictly local LAN calls** and must not be confused with cellular PSTN calls. See [docs/13-cellular-voice-limitations.md](docs/13-cellular-voice-limitations.md).

---

## 9. Backup, Recovery & Safety Warning

- Backups are stored locally under `./backups/` (`gitignored`, SHA-256 verified via `manifest.json`).
- Rollback any managed changes cleanly:
  ```sh
  python odu.py rollback --backup backups/odu_backup_YYYYMMDD_HHMMSS/odu_backup_YYYYMMDD_HHMMSS.tar.gz --apply
  ```
- **Safety:** This toolkit **never** flashes U-Boot/MTD/NAND partitions, **never** removes `cm`/`ztr69`/`hachi`, and **never** runs destructive `mstc_switch.sh` VLAN wipes. Modify only equipment you legally own; do not violate active ISP terms or telecom regulations.

---

## 10. Credits & License

- **License:** Newly authored code and documentation are released under the [MIT License](LICENSE). Third-party components retain their original licenses; see [NOTICE](NOTICE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Upstream Research:** Grateful acknowledgement to [dc-voltage/airtel-zyxel-4101-unlock](https://github.com/dc-voltage/airtel-zyxel-4101-unlock) (and [BlueNecko](https://github.com/BlueNecko)), [gpkumaran/aod311nk-ipa-offload](https://github.com/gpkumaran/aod311nk-ipa-offload) (background IPA-offload reference only), and the OpenWrt community. See [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md).
