# 06 — OpenWrt Environment & Package Setup (Stage D)

## Verified OS & Package Architecture

The tested Zyxel NR7002 / AOD4101ZYR unit ships an **OpenWrt 21.02.7 (`r16847-f8282da11e`)** userland on Linux **`5.4.238`** (`aarch64`). Do **not** flash generic OpenWrt `sysupgrade` images or D-Link DWR-2000M A3 installers onto this board.

When `odu.py discover` confirms `OPENWRT_RELEASE=21.02.7` and `uhttpd` is present:
- Flashing is skipped automatically.
- All customisation, LuCI, firewall, and SMS Gateway layers deploy cleanly onto `/overlay`.

---

## Resolving Vendor vs LuCI Web Port Conflicts

On stock/hybrid builds, vendor `mini_httpd1` listens on TCP `:80` and `mini_httpd2` listens on HTTPS `:443`, hiding LuCI (`uhttpd`).

`scripts/device/web_ports_setup.sh` solves this persistently without killing vendor supervision:

| Service | Final Port | Role |
|---|---|---|
| **`uhttpd`** | `0.0.0.0:80`, `[::]:80`, `0.0.0.0:443`, `[::]:443` | Serves OpenWrt LuCI and `/api/*` (`error_page '/cgi-bin/api'`) cleanly over both HTTP and HTTPS (`EC P-256` SAN cert), preventing browser HSTS hijacks. |
| **`mini_httpd2`** | `8443` (HTTPS) | Preserves original Airtel/Zyxel compiled `.cgi` WebUI on `https://192.168.0.1:8443/`. |
| **`mini_httpd1`** | `127.0.0.1:8080` | Keeps `/usr/bin/hachi` supervisor satisfied on loopback without blocking port `80`. |

---

## Official OpenWrt 21.02.7 Packages Used (Install via `opkg` on ODU)

This repository does **not** redistribute binary `.ipk` files. If `opkg` feeds are needed, configure `/etc/opkg.conf` (`arch aarch64_generic 15`) and official OpenWrt `21.02.7` feeds, then install only required runtime packages:

- **Core LuCI & Firewall:** `luci`, `luci-ssl`, `px5g-wolfssl`, `firewall`, `luci-app-firewall`
- **SMS Gateway Runtime:** `lua`, `luasocket`, `libubus-lua`, `luci-lib-nixio`, `luci-base`, `sqlite3-cli`
- **Optional LAN VoIP (`--with-voip`):** `asterisk`, `asterisk-pjsip`, `asterisk-codec-ulaw`, `asterisk-codec-alaw`, `asterisk-app-echo`
- **Optional LuCI Extras:** `luci-theme-openwrt-2020`, `luci-theme-material`, `luci-app-commands`, `luci-app-statistics`, `luci-app-vnstat2`
