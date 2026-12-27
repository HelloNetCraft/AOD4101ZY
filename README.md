# AOD4101ZY — Simple OpenWrt, Physical SIM & SMS Toolkit for Airtel Zyxel NR7002 / AOD4101ZYR

[![CI](https://github.com/HelloNetCraft/AOD4101ZY/actions/workflows/ci.yml/badge.svg)](https://github.com/HelloNetCraft/AOD4101ZY/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![OpenWrt 21.02.7](https://img.shields.io/badge/OpenWrt-21.02.7-00B5E2.svg)](docs/06-openwrt-setup.md)
[![Hardware: NR7002 / F4101](https://img.shields.io/badge/Target-NR7002%20%2F%20AOD4101ZYR-orange.svg)](docs/01-hardware-compatibility.md)

> [!CAUTION]
> **For Educational & Research Purposes Only:** Published strictly for learning, hardware research, and managing equipment you personally own. Do **not** use this on devices restricted by an active carrier contract.

Turn your **Airtel Zyxel NR7002 / AOD4101ZYR** (MitraStar F4101) outdoor 5G router into a clean, plug-and-play OpenWrt router with:

- **Physical SIM support** (auto-detects your carrier APN on boot; works even if you set it up before inserting a SIM)
- **Full OpenWrt LuCI web interface** (`http://192.168.0.1/`) + original Airtel interface kept safely at `https://192.168.0.1:8443/`
- **Modem Band Lock, Cell Lock & live 4G/5G signal view** inside LuCI (`Modem` menu)
- **Dual-stack IPv4 + IPv6 (464XLAT)** so Windows, Android, Linux, and downstream Wi-Fi routers get internet automatically
- **Local SMS Inbox & Sender** (`Modem -> SMS` inside LuCI)
- **Automatic local backup** saved before any router change

---

## Easiest Way to Use (Windows — Single `.exe` or `.bat`, No Python Needed)

1. Plug your PC's Ethernet cable into the ODU's LAN (`192.168.0.1`). Keep Wi-Fi on if your ODU has no SIM/internet yet so your PC can download the small OpenWrt LuCI packages automatically.
2. Download **[airtel_AOD4101ZY_installer.exe](airtel_AOD4101ZY_installer.exe)** (standalone Windows `.exe`) **or** **[airtel_AOD4101ZY_standalone.bat](airtel_AOD4101ZY_standalone.bat)**.
3. Double-click it, enter the ODU IP (press Enter for `192.168.0.1`), enter your router's **Serial Number / `admin` password**, and choose the SIM mode (`1` = Physical SIM).

Wait about 1 minute until verification finishes. It automatically detects if your ODU is stock/locked or already unlocked, adds any missing OpenWrt LuCI / SMS / downstream-router configs, saves a SHA-256 verified backup in `.\backups\`, and checks live health.

### After Setup
- **OpenWrt LuCI:** `http://192.168.0.1/` (username: `admin`, password: your ODU password)
- **Band Manager / Cell Lock / SMS:** Open the **Modem** menu in LuCI
- **Original Airtel WebUI:** `https://192.168.0.1:8443/`
- **Using a downstream TP-Link / GL.iNet router?** Keep its WAN on **untagged DHCP**. For TP-Link routers whose own LAN is `192.168.0.1`, change the TP-Link's LAN IP to `192.168.1.1` or `192.168.8.1` (otherwise WAN `192.168.0.x` collides with LAN `192.168.0.x` and TP-Link reports *No Internet Access*).
- **No SIM inserted yet?** Everything is already configured (`USE_USIM=1`). Just plug in your physical SIM later and power on the ODU — cellular internet and IPv4/IPv6 routing start automatically.

### Optional Flags (`airtel_AOD4101ZY_standalone.bat`)
```bat
airtel_AOD4101ZY_standalone.bat --sim 1 --yes     REM Default: permanently use Physical SIM
airtel_AOD4101ZY_standalone.bat --sim 0 --yes     REM Switch back to embedded eSIM
airtel_AOD4101ZY_standalone.bat --apn jionet      REM Force a specific APN
airtel_AOD4101ZY_standalone.bat --dry-run         REM Preview checks without changing the router
```

---

## Which Routers Are Supported?

| Part | Required Hardware / Firmware |
|---|---|
| Router | Airtel Zyxel **NR7002** / **AOD4101ZYR** (MitraStar F4101) |
| Chipset / Modem | MediaTek **MT6890 / T750** (`aarch64`) + Quectel **RG500L-ARS** |
| Switch | Airoha **AN8855** (`eth0` -> `br0`, `192.168.0.1`) |
| OS / Kernel | **OpenWrt 21.02.7** (`r16847-f8282da11e`) · Linux **`5.4.238`** |

> **Safety Check:** Do **not** run this on other ODU models (`RMDU`/`JRDU4311`, `JODU51741`, `JODU52041`, `AOD311NK`). The script checks the hardware first and stops automatically if the model does not match.

---

## Alternative: Python CLI (`odu.py`) or Linux

If you cloned the full repository (`Python 3.8+` and `ssh` installed, no `pip install` needed):

- **Windows:** Run `airtel_AOD4101ZY.bat` (or `scripts\windows\START.bat`)
- **Linux / macOS:** Run `./scripts/linux/install.sh doctor`

```sh
python odu.py doctor          # Check PC tools and ODU connection
python odu.py unlock --apply  # Enable LAN SSH on port 22
python odu.py discover        # Check router compatibility
python odu.py backup          # Save a local backup in ./backups/
python odu.py deploy --apply  # Install scripts, LuCI pages & SMS Gateway
python odu.py verify          # Test SSH, LuCI, routes, firewall & SMS
```

---

## Guides & Folder Layout

- **[airtel_AOD4101ZY_standalone.bat](airtel_AOD4101ZY_standalone.bat)** — Single-file Windows installer (recommended)
- **[airtel_AOD4101ZY.bat](airtel_AOD4101ZY.bat)** & **[odu.py](odu.py)** — Full repo CLI & launcher
- **[scripts/](scripts/)** — Router scripts (`device/core`, `device/network`, `device/luci`, `device/sms_gateway`, `recovery/`)
- **[docs/](docs/)** — Detailed step-by-step guides (`01` Hardware to `13` FAQ)
- **[tests/](tests/)** — Automated unit, integration, and secret checks

Published under the [MIT License](LICENSE). See [NOTICE](NOTICE), [Acknowledgements](docs/ACKNOWLEDGEMENTS.md), and [Third-Party Notices](docs/THIRD_PARTY_NOTICES.md).
