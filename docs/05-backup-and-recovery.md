# 05 — Backup Manifest & Recovery Procedures (Stage C)

## 1. Creating a Verified PC Backup

Always run a backup before any deployment or network change:

```sh
python odu.py backup
```

This uploads `scripts/recovery/backup_odu.sh` to `/tmp/`, collects `/etc/config/*`, init scripts, firewall/DNS/DHCP configs, switch (`swconfig dev switch0 show` + `switch an8855 acl get en`), routing tables, and custom scripts into a compressed archive, downloads it to `./backups/odu_backup_YYYYMMDD_HHMMSS/`, and generates `manifest.json` containing:

- Tar archive filename, byte size, and SHA-256 digest (`archive_sha256`).
- Every archived member's path, size, type, and SHA-256 hash.
- Verification status (`VERIFIED`).

> `./backups/` is listed in `.gitignore`. Never commit backup archives or `manifest.json` files to Git.

---

## 2. Automated Rollback

Preview first (default dry-run):

```sh
python odu.py rollback --backup backups/odu_backup_YYYYMMDD_HHMMSS/odu_backup_YYYYMMDD_HHMMSS.tar.gz
```

Execute rollback onto the ODU:

```sh
python odu.py rollback --backup backups/odu_backup_YYYYMMDD_HHMMSS/odu_backup_YYYYMMDD_HHMMSS.tar.gz --apply
```

Optional flags:
- `--remove-sms`: stops & disables `/etc/init.d/odu-smsd` during rollback.
- `--remove-voip`: stops & disables `/etc/init.d/asterisk` during rollback.

---

## 3. Physical & Hardware Recovery Options

| Recovery Channel | When to Use | Action |
|---|---|---|
| **LAN SSH (`admin@192.168.0.1:22`)** | Config or firewall issue while `br0` is still reachable | Stop `/etc/init.d/universal-cpe` or restore from backup archive. |
| **WebUI (`https://192.168.0.1:8443` / `:80`)** | SSH disabled or factory reset needed | Re-enable SSH via `RemMagSSH.cgi` or use vendor reset. |
| **Reset Pinhole** | Locked out of LAN SSH and WebUI | Hold physical Reset button ~10s while powered on until LEDs flash, then wait ~2 minutes. |
| **Internal UART (`/dev/ttyS0` @ `921600 8N1`)** | Soft-brick or broken `br0` init | Open enclosure, measure logic voltage (1.8V/3.3V — never force 5V TTL), stop `universal-cpe`, run `iptables -I INPUT 1 -i br0 -j ACCEPT` and `switch an8855 acl set en 0`. |

> **Never modify U-Boot, preloader, partition tables, or flash unverified images.**
