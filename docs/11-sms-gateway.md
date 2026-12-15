# 11 — Physical SIM SMS Gateway (`odu-smsd` & HTTP API)

## 1. Architecture Overview

- **Daemon (`S98odu-smsd`):** `/usr/bin/odu-smsd` (supervised via `procd`, `/etc/init.d/odu-smsd`).
- **Modem AT Transport:** Connects to `/dev/adb_atci_socket` under exclusive `/var/run/modem_at.lock` (`flock`) shared with `/usr/bin/mipc_wan_cli`, closing the socket immediately after each transaction so Band Manager / Cell Lock never stall.
- **Storage Engine:** `/usr/lib/lua/odu_sms/db.lua` persists messages in `/etc/odu_sms/sms.db` (SQLite3 with `CAST(X'...' AS TEXT)` hex encoding for full UTF-8/emoji safety) and stores the 256-bit API token in `/etc/odu_sms/api_token` (`chmod 600`).
- **PDU Codec:** `/usr/lib/lua/odu_sms/pdu.lua` implements GSM 03.38 (including extension table), 16-bit UCS-2 Unicode, and concatenated multipart UDH headers.
- **Multi-Storage Polling & IMS Recovery:** Polls both `"SM"` (SIM) and `"ME"` (modem NV) via `AT+CMGL=4` every 4 seconds (plus immediate `+CMTI` trigger), reassembles multipart PDUs, deduplicates via `msg_uuid`, and automatically cycles `mipc_wan_cli --ims_set_config 0 -> 1` if `+CIREG?` reports unregistered after reboot.

---

## 2. Authenticated HTTP API (`/www/cgi-bin/api`)

Served via `uhttpd.main.error_page='/cgi-bin/api'`. Rejects non-RFC1918 source IPs (`HTTP 403`) and requires either `Authorization: Bearer <token>` (`X-API-Key: <token>`) or a valid `Authorization: LuCI <sid>` session (`HTTP 401` otherwise).

| Endpoint | Purpose |
|---|---|
| `GET /api/sms/status` | Modem socket status, IMS registration, SMSC, storage count, DB counts |
| `GET /api/sms/conversations` | Conversation threads grouped by peer number with unread badges |
| `GET /api/sms/messages?limit=200&q=` | Message list with optional search filter |
| `GET /api/sms/messages/{id}` | Single message lookup (`?mark_read=1`) |
| `POST /api/sms/send` | JSON `{"to":"+15550100","text":"Hello"}` — queues, wakes `odu-smsd`, returns status |
| `POST /api/sms/messages/{id}/read` | Marks single message read |
| `POST /api/sms/conversations/{peer}/read` | Marks thread read |
| `DELETE /api/sms/messages/{id}` | Deletes stored SMS record |
| `GET /api/sms/token` / `POST /api/sms/token/rotate` | Retrieve or rotate `/etc/odu_sms/api_token` |

---

## 3. Security & Privacy Rules

- TCP ports `17171`/`17172` (`atcid`) are dropped on **both** WAN and LAN (`br0`) so LAN clients cannot bypass API auth to run raw AT commands.
- `odu-smsd` never logs IMSI, ICCID, SIM PIN, API tokens, or private message text.

---

## 4. Verification Commands

```sh
# Confirm authentication enforcement & live status via toolkit
python odu.py verify

# Direct verification on LAN PC (use token from /etc/odu_sms/api_token or LuCI Token panel)
curl -i http://192.168.0.1/api/sms/status
curl -s -H "Authorization: Bearer <YOUR_API_TOKEN>" http://192.168.0.1/api/sms/status
```
