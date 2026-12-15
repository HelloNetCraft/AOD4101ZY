# 03 — Initial Connection & Stock Inspection (Stage B)

## 1. Verify Physical Link & Gateway IP

After connecting your computer to the ODU PoE LAN port, run:

```sh
python odu.py doctor
```

Expected states on a **stock** (unmodified) Airtel Zyxel AOD4101ZYR ODU:
- `TCP 80 (HTTP)`: `OPEN` (stock Airtel_FWA / `mini_httpd` WebUI)
- `TCP 443 (HTTPS)`: `OPEN`
- `TCP 22 (SSH)`: `CLOSED` (before running `odu.py unlock`)
- `TCP 23 (Telnet)`: `CLOSED`
- `TCP 5555 (ADB)`: `CLOSED`

Expected states if **already unlocked** with OpenWrt LuCI:
- `TCP 22 (SSH)`: `OPEN` (Dropbear SSH)
- `HTTP /cgi-bin/luci/`: status `200` or `403` (OpenWrt LuCI login page)

---

## 2. Stock WebUI Authentication Prerequisites

To unlock SSH on a stock ODU (`TCP 22` closed), you must know the valid WebUI `admin` password printed on your physical unit's label (or configured by you).

- `odu.py` does **not** ship hardcoded serial passwords.
- Never attempt brute-force guesses: stock `login.cgi` enforces a **lockout timer** (e.g., 300 seconds) after 3 failed login attempts (`id_Auth_Error=ON`, `id_Auth_LockTime`).
- Do **not** require Telnet or ADB for initial onboarding.
