# 09 — Professional LuCI Interface & Modem Pages

## 1. WebUI Layout

- **OpenWrt LuCI:** `http://192.168.0.1/` and `https://192.168.0.1/` (served by `uhttpd`)
- **Stock Airtel/Zyxel WebUI (Preserved):** `https://192.168.0.1:8443/` (served by `mini_httpd2`)

---

## 2. Dashboard Overview Widgets (`/www/luci-static/resources/view/status/include/`)

| Widget | File | Real Data Source |
|---|---|---|
| **CPU Load** | `18_cpu.js` | Per-core & total CPU deltas computed from `/proc/stat`. |
| **Thermal Sensors** | `27_temperature.js` | Live sequential `mipc_wan_cli --at_cmd=AT+QTEMP` (CPU, 5G baseband, PA NTCs, PMIC). |
| **5G/4G Cellular Status** | `35_cellular.js` | `/tmp/cellular_status.json` updated by `update_cellular_status.sh` + `parseServingCells`. |

### Signal Metric Order & Accuracy Rules

1. **RSSI (CSQ)** (`AT+CSQ`, index < 32 mapped to `-113 + 2 * csq` dBm)
2. **SS-RSRP** (`AT+CESQ` slot 7 on 5G NR; `AT+EDMFAPP=6,10` field 10 on 4G LTE)
3. **SS-RSRQ** (`AT+CESQ` slot 8 on 5G NR; slot 5 on 4G LTE)
4. **SS-SINR** (**5G NR only** — omitted rather than fabricated on 4G LTE)

---

## 3. Custom Modem Pages (`Modem` Menu)

- **Band Management (`/admin/modem/band` -> `bandmanager.js`):**
  - Uses verified no-leading-comma MediaTek `AT+EPBSEH="gsm","umts","lte","nr"` syntax.
  - Exposes only confirmed supported hardware bands (`n1, n3, n40, n78` and `B1, B3, B40`) and highlights the active serving cell band.
- **Cell Lock (`/admin/modem/celllock` -> `celllock.js`):**
  - Uses verified MediaTek `AT+EMMCHLCK=?` RAT codes (`7` = 4G LTE, `11` = 5G NR, `2` = 3G UTRAN): `AT+EMMCHLCK=1,<rat>,0,<arfcn>,<pci>`.
  - Pre-fills PCC/SCC values using strict `[0, 2, band]` `parseServingCells` logic.
  - After applying lock + `AT+CFUN=4 -> AT+CFUN=1`, invokes `/usr/bin/modem_reconnect.sh` automatically so data + `464-clatd` recover cleanly without manual intervention.
- **SMS Gateway (`/admin/modem/sms` -> `sms.js`):** See [11-sms-gateway.md](11-sms-gateway.md).
- **Local VoIP Phone (`/admin/modem/voip` -> `voip.js`, optional):** See [12-lan-voip.md](12-lan-voip.md).
