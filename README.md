# AOD4101ZY — Airtel Zyxel NR7002 / AOD4101ZYR Customisation & OpenWrt Toolkit

[![CI](https://github.com/HelloNetCraft/AOD4101ZY/actions/workflows/ci.yml/badge.svg)](https://github.com/HelloNetCraft/AOD4101ZY/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![OpenWrt 21.02.7](https://img.shields.io/badge/OpenWrt-21.02.7-00B5E2.svg)](docs/06-openwrt-setup.md)
[![Hardware: NR7002 / F4101](https://img.shields.io/badge/Target-NR7002%20%2F%20AOD4101ZYR-orange.svg)](docs/01-hardware-compatibility.md)

> [!CAUTION]
> **For Educational & Research Purposes Only:** This repository and all accompanying scripts are published strictly for educational study, hardware/firmware interoperability research, and lawful administration of devices you personally own. Do **not** use this project to violate carrier terms of service or modify equipment under an active ISP service agreement.

OpenWrt customisation, dual-stack 464XLAT routing, custom LuCI modem UI, and persistent SIM **SMS Gateway** toolkit for the **Airtel Zyxel NR7002 / AOD4101ZYR (MitraStar F4101)** 5G ODU.

---

## Supported Hardware

| Component | Target Specification |
|---|---|
| Device | Airtel Zyxel **NR7002** / **AOD4101ZYR** (MitraStar F4101) |
| SoC / Modem | MediaTek **MT6890 / T750** (`aarch64`) + Quectel **RG500L-ARS** |
| Switch | Airoha **AN8855** (`2.5GbE` PoE -> `eth0` -> `br0`) |
| OS / Kernel | **OpenWrt 21.02.7** (`r16847-f8282da11e`) · Linux **`5.4.238`** |
| LAN Gateway | `192.168.0.1/24` · Dropbear SSH TCP `22` |

> **Compatibility Warning:** Do **not** run this on other ODU models (`RMDU`/`JRDU4311`, `JODU51741`, `JODU52041`, `AOD311NK`). `odu.py` stops automatically if hardware identity checks fail.

---

## Quick Start

**Requirements:** Python **3.8+** (`stdlib` only — no `pip install`), OpenSSH (`ssh`), and Ethernet connected to the ODU LAN (`192.168.0.1`).

- **Windows (Standalone Single-File — No Python/Repo Needed):** Copy **[airtel_AOD4101ZY_standalone.bat](airtel_AOD4101ZY_standalone.bat)** anywhere and run it (defaults to permanent Physical USIM `USE_USIM=1`, embeds all 26 device/LuCI/SMS artifacts, auto-creates local backup, enables LuCI/464XLAT/SMS).
- **Windows (Repo Launcher):** Run **[airtel_AOD4101ZY.bat](airtel_AOD4101ZY.bat)** (or menu launcher `scripts\windows\START.bat`).
- **Linux / macOS:** Run `./scripts/linux/install.sh doctor`.

### CLI Workflow (`odu.py`)

```sh
python odu.py doctor          # Host & ODU connectivity check
python odu.py unlock --apply  # Enable LAN SSH on stock WebUI (if port 22 is closed)
python odu.py discover        # Verify exact NR7002 / AOD4101ZYR compatibility
python odu.py backup          # Save SHA-256 verified backup into ./backups/
python odu.py deploy --apply  # Deploy customisation scripts, LuCI, firewall & SMS Gateway
python odu.py verify          # Verify live SSH, LuCI, routes, ACS safety & SMS API
python odu.py diagnostics     # Save redacted diagnostic report to ./diagnostics/
```

---

## Repository Structure

```text
AOD4101ZY/
├── airtel_AOD4101ZY_standalone.bat  # Zero-dependency single-file Windows installer (Physical SIM + LuCI + SMS)
├── airtel_AOD4101ZY.bat             # Repo-backed Windows end-to-end installer
├── odu.py                 # Cross-platform CLI entrypoint
├── src/                   # Modular Python 3 stdlib toolkit
├── scripts/
│   ├── device/            # core/, network/, luci/, sms_gateway/
│   ├── recovery/          # backup_odu.sh, restore_odu.sh
│   ├── windows/           # START.bat, install.ps1, check_env.ps1
│   └── linux/             # install.sh, check_env.sh
├── docs/                  # 01..13 guides, changelog & third-party notices
└── tests/                 # Unit, integration & secret-redaction tests
```

---

## Documentation Index

- [01 — Hardware Compatibility](docs/01-hardware-compatibility.md) · [02 — Prerequisites](docs/02-prerequisites.md) · [03 — Initial Connection](docs/03-initial-connection.md)
- [04 — SSH Setup](docs/04-ssh-unlock.md) · [05 — Backup & Recovery](docs/05-backup-and-recovery.md) · [06 — OpenWrt Setup](docs/06-openwrt-setup.md)
- [07 — Automatic Installation](docs/07-automatic-installation.md) · [08 — Network & Cellular](docs/08-network-and-cellular.md) · [09 — LuCI Interface](docs/09-luci-interface.md)
- [10 — ACS Management](docs/10-acs-management.md) · [11 — SMS Gateway](docs/11-sms-gateway.md) · [12 — Troubleshooting](docs/12-troubleshooting.md) · [13 — FAQ](docs/13-faq.md)

---

## Credits & License

Published strictly for educational and research purposes under the [MIT License](LICENSE). See [NOTICE](NOTICE), [Acknowledgements](docs/ACKNOWLEDGEMENTS.md), [Third-Party Notices](docs/THIRD_PARTY_NOTICES.md), and [Changelog](docs/CHANGELOG.md).
