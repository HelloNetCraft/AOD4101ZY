# 07 — Automatic Installation (Windows & CLI)

For most Windows users, **[airtel_AOD4101ZY_standalone.bat](../airtel_AOD4101ZY_standalone.bat)** is the easiest way to install everything on an **Airtel Zyxel NR7002 / AOD4101ZYR** unit.

- **No Python or extra repo files needed:** `airtel_AOD4101ZY_standalone.bat` works by itself on Windows 10/11 (PowerShell + built-in OpenSSH).
- **Works even before inserting a SIM:** It enables physical SIM mode (`USE_USIM=1`) automatically so you can insert a Jio/Airtel/Vi SIM later and get plug-and-play IPv4 + IPv6 internet.
- **No-internet fallback for LuCI:** If the router cannot run `opkg install` due to stripped vendor `opkg` metadata, your PC downloads the verified OpenWrt `21.02.7` LuCI `.ipk` packages and installs them cleanly onto the router.

If you prefer the full Python toolkit (which also creates local SHA-256 backups and supports diagnostics/rollback), use [airtel_AOD4101ZY.bat](../airtel_AOD4101ZY.bat) or `odu.py`.

---

## Option 1: Standalone One-File Installer (`airtel_AOD4101ZY_standalone.bat`)

1. Connect your PC directly to the ODU LAN port (router IP `192.168.0.1`).
2. Double-click `airtel_AOD4101ZY_standalone.bat` (or run it from Command Prompt).
3. Enter your router `admin` password when asked.
4. Wait for the setup and automatic verification to finish, then open `http://192.168.0.1/`.

---

## Option 2: Full Python Toolkit (`airtel_AOD4101ZY.bat` & `odu.py`)

Run directly by double-clicking `airtel_AOD4101ZY.bat` or from Windows CMD / PowerShell:

```bat
REM Standard automatic deployment (unlocks SSH if closed, discovers, backs up, deploys LuCI + SMS, verifies)
airtel_AOD4101ZY.bat

REM Target a physical USIM (e.g. Jio SIM) with no confirmation pause
airtel_AOD4101ZY.bat --sim 1 --yes

REM Preview without modifying the ODU
airtel_AOD4101ZY.bat --dry-run
```

---

## Complete Command Reference

| Command | Mode | Purpose |
|---|---|---|
| `python odu.py doctor` | Read-only | Check host Python/SSH, ODU ports, HTTP LuCI, and SSH host key fingerprint. |
| `python odu.py unlock [--apply]` | Preview / Live | Authenticate to stock `RemMagSSH.cgi` and enable LAN Dropbear SSH (`--apply` mutates). |
| `python odu.py discover` | Read-only | Probe board, kernel, OpenWrt release, CCCI/MIPC, and validate compatibility matrix. |
| `python odu.py backup` | PC Write Only | Collect configs/state on ODU `/tmp`, download `.tar.gz`, verify SHA-256 `manifest.json`. |
| `python odu.py deploy [--apply]` | Preview / Live | Backup first, inspect switch read-only, upload LF-normalized bundle with MD5 verification, enable `universal-cpe` & `odu-smsd`. |
| `python odu.py configure [--sim-mode auto\|1\|0] [--apn APN] [--apply]` | Preview / Live | Write carrier-neutral `/etc/universal_cpe.conf` and apply safely. |
| `python odu.py verify` | Read-only | Validate SSH, vendor process safety, LuCI, dual-stack WAN/LAN routes, DNS & SMS API. |
| `python odu.py diagnostics` | Read-only | Save full hardware/network/switch/SMS diagnostics with secrets redacted to `./diagnostics/`. |
| `python odu.py rollback --backup <archive> [--apply]` | Preview / Live | Verify archive SHA-256 and restore backed-up configs cleanly. |

---

## Recommended First-Time Workflow

```sh
python odu.py doctor
python odu.py unlock --apply      # Only if SSH TCP 22 is closed
python odu.py discover            # Verify EXACT_MATCH / COMPATIBLE_VARIANT
python odu.py backup              # Save SHA-256 verified backup locally
python odu.py deploy              # Inspect exact file list (dry-run)
python odu.py deploy --apply      # Apply scripts, LuCI, firewall, and SMS Gateway
python odu.py verify              # Confirm live dual-stack, LuCI & SMS status
```
