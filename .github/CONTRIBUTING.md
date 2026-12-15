# Contributing to AOD4101ZY

Thank you for helping improve open-source documentation and safe management tooling for the **Airtel Zyxel NR7002 / AOD4101ZYR (MitraStar F4101)** platform.

## Ground Rules

1. **Strict Hardware Scoping:** Only contribute changes verified on **NR7002 / AOD4101ZYR / MitraStar F4101 (MT6890 / RG500L-ARS)**. Never merge scripts, binaries, DTS blobs, or AT commands from unrelated ODUs (`RMDU/JRDU4311`, `JODU51741`, `JODU52041`, `AOD311NK`).
2. **Never Commit Secrets or Private Data:** Do not commit device passwords, serial numbers (`AZYOD*`), IMSI/IMEI/ICCID, phone numbers, real carrier IPv6 prefixes, local backups, or proprietary vendor binaries. Run `python -m unittest discover -s tests` before opening a PR.
3. **Document Real Hardware Evidence:** Every hardware or modem AT claim must state the exact firmware version (`OPENWRT_RELEASE` / `CGMR` / board revision) and classify changes under `VERIFIED ON HARDWARE` or `VERIFIED IN SOFTWARE TESTS`.
4. **No Destructive Switch or Flash Scripts:** Never add blind `switch ... vlan destroy` wipes or unverified flash/MTD/U-Boot writers.
5. **Preserve Essential Vendor Daemons:** Any device script modification must leave `/usr/sbin/cm`, `/usr/bin/ztr69`, and `/usr/bin/hachi` intact to avoid hardware watchdog reboots.

## Development Workflow

```bash
python -m unittest discover -s tests -v
```
