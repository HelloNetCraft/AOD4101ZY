# 12 — Optional LAN VoIP PBX (`Asterisk 18` + `ODU Phone`)

> **CRITICAL DISTINCTION:** This component provides **local LAN-only SIP/RTP extension calling** (`1001`, `1002`, `1003`, `600`, `601`) over Wi-Fi/Ethernet. It does **NOT** make cellular PSTN phone calls through the SIM card. See [13-cellular-voice-limitations.md](13-cellular-voice-limitations.md).

---

## 1. Server Components (Optional `--with-voip`)

When deployed with `python odu.py deploy --with-voip --apply` (after installing Asterisk packages via OpenWrt `opkg`):

- **Asterisk Version Target:** `18.15.1-1` with `PJSIP` (`udp` & `tcp` bound strictly to `192.168.0.1:5060`).
- **Security:** `acl.conf` restricts PJSIP (`lan_acl`) to RFC1918/local subnets, and firewall drops WAN ports `5060`/`5061`/RTP `10000:10100`.
- **Init Script (`scripts/device/asterisk.init`, `S99asterisk`):** Automatically restores the `asterisk` user entry (`385:385`) when vendor boot regenerates `/etc/passwd`, and waits for `192.168.0.1` on `br0`.
- **Configured Dialplan Extensions (`setup_voip_pbx.sh`):**
  - `1001`: Main Phone
  - `1002`: Secondary Phone
  - `1003`: Computer Softphone
  - `600`: Bidirectional RTP Echo Test (`ulaw`/`alaw`)
  - `601`: 1 kHz Milliwatt Audio Test Tone
  - PSTN prefixes (`_+X.` / 10-digit): Explicitly play congestion tone rather than faking cellular calls.

---

## 2. `ODU Phone` Android Client ([android/ODU_Phone/](../android/ODU_Phone/))

Clean Kotlin / Material 3 Android application using `linphone-sdk-android` (GPLv3 — see [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)) and OkHttp:

- Features: Material 3 Dialer, Local + Android `ContactsContract` contacts, Call History, In-Call controls (Mute/Keypad/Speaker/Hold/End), Settings, and integrated SMS Inbox/Compose via `/api/sms/*`.
- Build APK locally with Android Studio or Gradle:
  ```powershell
  Set-Location android\ODU_Phone
  .\gradlew.bat assembleDebug
  ```
- Configure **Settings** with `192.168.0.1`, port `5060`, extension `1001`/`1002`, generated SIP password (from `/etc/odu_sms/voip_accounts.json` or LuCI **Modem -> VoIP Phone**), and API Bearer token.

---

## 3. Removing LAN VoIP Safely (Keep SMS Working)

```sh
/etc/init.d/asterisk stop
/etc/init.d/asterisk disable
opkg remove --force-removal-of-dependent-packages asterisk asterisk-pjsip
```
`/etc/init.d/odu-smsd` and `/etc/odu_sms/sms.db` remain completely unaffected.
