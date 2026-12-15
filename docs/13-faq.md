# 15 — Frequently Asked Questions (FAQ)

### Q1: Does this project flash a new custom OpenWrt firmware image?
**No.** The Zyxel NR7002 / AOD4101ZYR already runs an OpenWrt `21.02.7` (`r16847-f8282da11e`) userland on Linux `5.4.238`. This toolkit never modifies U-Boot, preloader, or NAND/MTD partitions.

### Q2: Can I use this repository on RMDU/JRDU4311, JODU51741, JODU52041, or AOD311NK?
**No.** Different ODU hardware models use incompatible partitions, switches, AT commands, or modems. `odu.py discover` and `odu.py deploy` abort automatically on mismatched hardware.

### Q3: Why shouldn't I run `mstc_switch.sh` from older guides?
Because `mstc_switch.sh` runs `switch_airoha an8855 vlan destroy 0-4095`, wiping live switch VLAN tables blindly. This repository replaces it with read-only `mstc_switch_inspect.sh` and conditional ACL/rate-limit clearing without touching VLANs.

### Q4: Why shouldn't I disable `/usr/sbin/cm` or `/usr/bin/ztr69`?
`/usr/bin/hachi` actively monitors `cm`, `ztr69`, and `mini_httpd1`, and triggers hardware reboots when they stop. Blocking TCP `7547` + DNS sinkholes isolates TR-069 safely without triggering reboots.

### Q5: Can I switch between Physical USIM and Embedded eSIM?
**Yes.** Configure via CLI:
```sh
python odu.py configure --sim-mode 1 --apply   # Physical USIM (AT+ESIMMAP=1)
python odu.py configure --sim-mode 0 --apply   # Embedded eSIM (AT+ESIMMAP=2)
python odu.py configure --sim-mode auto --apply
```

### Q6: What SIM carriers are supported?
Any carrier supported by the modem RF bands (`n1/n3/n40/n78` and `B1/B3/B40`), including IPv6-only networks (via `464XLAT`) and native IPv4/IPv6 dual-stack networks.
