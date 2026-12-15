# 07 — Automatic End-to-End Installation (`odu.py` & `airtel_AOD4101ZY.bat`)

`odu.py` implements the entire verified workflow in one standard-library Python CLI. Mutating steps default to **dry-run** and require `--apply`. For Windows users onboarding another unit of the same **NR7002 / AOD4101ZYR** model, [airtel_AOD4101ZY.bat](../airtel_AOD4101ZY.bat) automates Steps 1–6 in a single guided run.

---

## Automatic Windows Batch Installer (`airtel_AOD4101ZY.bat`)

Run directly by double-clicking `airtel_AOD4101ZY.bat` or from Windows CMD / PowerShell:

```bat
REM Standard automatic deployment (unlocks SSH if closed, discovers, backs up, deploys LuCI + SMS, verifies)
airtel_AOD4101ZY.bat

REM Target a physical USIM (e.g. Jio SIM) with no confirmation pause
airtel_AOD4101ZY.bat --sim 1 --yes

REM Preview without modifying the ODU
airtel_AOD4101ZY.bat --dry-run

REM Also deploy optional LAN VoIP PBX (after installing asterisk via opkg)
airtel_AOD4101ZY.bat --with-voip
```

---

## Complete Command Reference

| Command | Mode | Purpose |
|---|---|---|
| `python odu.py doctor` | Read-only | Check host Python/SSH, ODU ports, HTTP LuCI, and SSH host key fingerprint. |
| `python odu.py unlock [--apply]` | Preview / Live | Authenticate to stock `RemMagSSH.cgi` and enable LAN Dropbear SSH (`--apply` mutates). |
| `python odu.py discover` | Read-only | Probe board, kernel, OpenWrt release, CCCI/MIPC, and validate compatibility matrix. |
| `python odu.py backup` | PC Write Only | Collect configs/state on ODU `/tmp`, download `.tar.gz`, verify SHA-256 `manifest.json`. |
| `python odu.py deploy [--with-voip] [--apply]` | Preview / Live | Backup first, inspect switch read-only, upload LF-normalized bundle with MD5 verification, enable `universal-cpe` & `odu-smsd`. |
| `python odu.py configure [--sim-mode auto\|1\|0] [--apn APN] [--apply]` | Preview / Live | Write carrier-neutral `/etc/universal_cpe.conf` and apply safely. |
| `python odu.py verify` | Read-only | Validate SSH, vendor process safety, LuCI, dual-stack WAN/LAN routes, DNS, SMS API & VoIP status. |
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

To also deploy optional LAN-only Asterisk PJSIP VoIP (`1001`–`1003`, `600`, `601`) after installing `asterisk` packages via `opkg`:

```sh
python odu.py deploy --with-voip --apply
```
