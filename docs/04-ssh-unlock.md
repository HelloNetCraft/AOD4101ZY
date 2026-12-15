# 04 — Authorized LAN SSH Unlock (Stage B)

## How Stock SSH Enablement Works

On stock Airtel Zyxel `AOD4101ZYR` firmware, `mini_httpd` exposes `/cgi-bin/login.cgi` and `/cgi-bin/RemMagSSH.cgi`. `src/device/ssh_unlock.py` automates the exact browser flow:

1. Fetches `/cgi-bin/login.cgi` to obtain CSRF cookie (`csrftoken`) and session nonce `id_SID_Reference`.
2. Computes `MD5("<password>:<sid>")` and authenticates to `login.cgi` (`submitValue=2`) to establish `COOKIE_SESSION_KEY`.
3. Fetches `/cgi-bin/RemMagSSH.cgi` and parses existing hidden form fields dynamically.
4. Submits `SSHAccessInterface=LAN`, `SSHservicePort=22`, and `RemMagSSH_H=1` so Dropbear listens **only on the LAN interface (`br0`)**.
5. Probes TCP port `22` to confirm Dropbear actually started and returns an SSH banner.

---

## Safe Command Sequence

```sh
# 1. Preview without touching the ODU
python odu.py unlock

# 2. Optional: inspect current WebUI SSH form fields without changing them
python odu.py unlock --dump-only --apply

# 3. Enable LAN-only SSH on port 22 (prompts interactively for password via getpass)
python odu.py unlock --apply
```

If the stock WebUI is served strictly over HTTPS on your firmware revision, add `--https`:

```sh
python odu.py unlock --https --apply
```

---

## SSH Host-Key Verification

- `odu.py` pins the ODU's Dropbear host key in `./backups/known_hosts` (or a custom `--known-hosts` path) with `StrictHostKeyChecking=accept-new` by default, or strict `StrictHostKeyChecking=yes` when `--strict-host-key` is passed.
- Any subsequent host-key mismatch aborts immediately rather than bypassing SSH host verification.
- SSH must stay blocked from public cellular WAN interfaces (`ccmni+` and `464-clatd`).
