# AOD4101ZY — Airtel Zyxel NR7002 / AOD4101ZYR Customisation & OpenWrt Toolkit

[![CI](https://github.com/HelloNetCraft/AOD4101ZY/actions/workflows/ci.yml/badge.svg)](https://github.com/HelloNetCraft/AOD4101ZY/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![OpenWrt 21.02.7](https://img.shields.io/badge/OpenWrt-21.02.7-00B5E2.svg)](docs/06-openwrt-setup.md)
[![Hardware: NR7002 / F4101](https://img.shields.io/badge/Target-NR7002%20%2F%20AOD4101ZYR-orange.svg)](docs/01-hardware-compatibility.md)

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

## Quick Start (Automatic)

**Requirements:** Python **3.8+** (`stdlib` only — no `pip install`), OpenSSH (`ssh`), and Ethernet connected to the ODU LAN (`192.168.0.1`).

- **Windows (Automatic One-Click):** Double-click **[airtel_AOD4101ZY.bat](airtel_AOD4101ZY.bat)** or run:
  ```bat
  airtel_AOD4101ZY.bat
  ```
- **Windows Menu / Linux:** Run [START.bat](START.bat) (`install.ps1`) on Windows or `./install.sh doctor` on Linux.

### CLI Workflow (`odu.py`)

```sh
python odu.py doctor          # Host & ODU connectivity check
python odu.py unlock --apply  # Enable LAN SSH on stock WebUI (if port 22 is closed)
python odu.py discover        # Verify exact NR7002 / AOD4101ZYR compatibility
python odu.py backup          # Save SHA-256 verified backup into ./backups/
python odu.py deploy --apply  # Deploy scripts, LuCI, firewall & SMS Gateway
python odu.py verify          # Verify live SSH, LuCI, routes, ACS safety & SMS API
python odu.py diagnostics     # Save redacted diagnostic report to ./diagnostics/
```

---

## Included Features (All Verified on Hardware)

| Feature | Details | Docs |
|---|---|---|
| **LAN SSH & Backup/Rollback** | `RemMagSSH.cgi` LAN SSH enablement; `.tar.gz` + SHA-256 `manifest.json` rollback | [04](docs/04-ssh-unlock.md) · [05](docs/05-backup-and-recovery.md) |
| **Dual-Stack & AN8855 Switch** | Dynamic `ccmni*` WAN, `464-clatd` IPv4 over IPv6, SLAAC/DHCPv4, router-ready | [08](docs/08-network-and-cellular.md) |
| **Non-Disruptive ACS Safety** | Blocks TCP `7547` + DNS sinkholes while keeping `cm`/`ztr69`/`hachi` intact | [10](docs/10-acs-management.md) |
| **LuCI + Modem UI** | LuCI on `:80`/`:443`, stock UI on `:8443`, CPU/Temp/5G, Band Manager & Cell Lock | [09](docs/09-luci-interface.md) |
| **Physical SIM SMS Gateway** | `odu-smsd` daemon, SQLite DB, GSM-7/UCS-2/multipart & `/api/sms/*` REST API | [11](docs/11-sms-gateway.md) |

---

## Documentation Index

- [01 — Hardware Compatibility](docs/01-hardware-compatibility.md) · [02 — Prerequisites](docs/02-prerequisites.md) · [03 — Initial Connection](docs/03-initial-connection.md)
- [04 — SSH Setup](docs/04-ssh-unlock.md) · [05 — Backup & Recovery](docs/05-backup-and-recovery.md) · [06 — OpenWrt Setup](docs/06-openwrt-setup.md)
- [07 — Automatic Installation](docs/07-automatic-installation.md) · [08 — Network & Cellular](docs/08-network-and-cellular.md) · [09 — LuCI Interface](docs/09-luci-interface.md)
- [10 — ACS Management](docs/10-acs-management.md) · [11 — SMS Gateway](docs/11-sms-gateway.md) · [12 — Troubleshooting](docs/12-troubleshooting.md) · [13 — FAQ](docs/13-faq.md)

---

## Safety, Credits & License

- **Safety:** Never flashes U-Boot/MTD partitions, never runs destructive VLAN wipes, and keeps vendor supervisors intact. Modify only hardware you legally own.
- **Credits:** MIT License ([LICENSE](LICENSE)); upstream research attribution in [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md), [NOTICE](NOTICE), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
