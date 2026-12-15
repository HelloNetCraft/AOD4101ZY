# Security Policy

## Supported Scope

Security updates and fixes apply to the latest `main` branch of `HelloNetCraft/AOD4101ZY` targeting **Airtel Zyxel NR7002 / AOD4101ZYR (MitraStar F4101, MediaTek MT6890/T750, OpenWrt 21.02.7)**.

## Security Principles Enforced by This Toolkit

1. **LAN-Only Administration:** Dropbear SSH (TCP `22`), LuCI HTTP/HTTPS (`80`/`443`), Airtel legacy WebUI (`8443`), optional Asterisk PJSIP (`5060`/RTP `10000-10100`), and optional ADB (`5555`) are firewalled from public cellular WAN interfaces (`ccmni+` and `464-clatd`).
2. **Raw Modem Socket Lockdown:** Internal `atcid` TCP ports `17171`/`17172` are blocked on both LAN (`br0`) and WAN (`ccmni+`/`464-clatd`) so LAN clients cannot issue unauthenticated AT commands directly.
3. **Authenticated SMS / API Endpoint:** `/www/cgi-bin/api` requires either a validated active LuCI `ubus` session (`Authorization: LuCI <sid>`) or the 256-bit Bearer/X-API-Key token stored at `/etc/odu_sms/api_token` (`chmod 600`), and restricts access to RFC1918/local client IPs (`HTTP 403` otherwise).
4. **No Hardcoded Passwords or Secrets:** `odu.py` prompts interactively via `getpass` or reads runtime environment variables; no default serial passwords are shipped.
5. **Diagnostic Redaction:** `python odu.py diagnostics` automatically scrubs IMEI, IMSI, ICCID, Zyxel serials, API tokens, SIP passwords, private keys, carrier global IPv6 prefixes, and E.164 phone numbers.

## Reporting a Vulnerability

- **Do NOT open public GitHub issues containing real device logs, tokens, passwords, IMEI/IMSI, or reachable public IPv6 addresses.**
- Use GitHub **Private Vulnerability Reporting / Security Advisories** or contact the repository maintainers directly with redacted reproduction steps.
