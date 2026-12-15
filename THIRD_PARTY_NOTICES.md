# Third-Party Notices & Licensing Compliance

This project preserves existing third-party copyright notices and separates independently authored MIT-licensed code from adapted or runtime-linked third-party software.

---

## 1. Upstream Repository Licensing Note (`dc-voltage/airtel-zyxel-4101-unlock`)

- While `dc-voltage/airtel-zyxel-4101-unlock` displays an MIT badge in its `README.md`, commit `f5ed35c` does not contain a root `LICENSE` file.
- Accordingly, proprietary executables (`adbd_usb`), vendor web UI files (`web/*`, `zyxel_logo.png`), and unmodified vendor/modem binaries (`atcid`, `mipc_wan_cli`, `libmipc_msg.so`, `libql_mipc.so`) are **excluded** from this public repository.
- OpenWrt netifd protocol handler concepts (`scripts/device/464xlat.sh`) and adapted shell templates retain their original architecture/OpenWrt attribution without claiming third-party ownership or relicensing upstream proprietary material under MIT.

---

## 2. Modified OpenWrt Scripts Included in `scripts/device/`

| File | Upstream / License | Modification Summary |
|---|---|---|
| `scripts/device/464xlat.sh` | OpenWrt `464xlat` netifd protocol handler (**GPL-2.0-only**) | Added `table prelocal` inbound IPv6 routing, `192.0.0.1/32` source binding, MTU `1400`/`TCPMSS 1340`, and idempotent NAT/forwarding rules. Remains under GPL-2.0. |
| `scripts/device/asterisk.init` | Copyright (C) 2014 OpenWrt.org (**GPL-2.0 / Apache-2.0**) | Added `ensure_asterisk_user()` recovery (mitigating vendor `/etc/passwd` reset) and `br0` IP readiness wait before startup. Preserves original OpenWrt copyright header. |

---

## 3. On-Device OpenWrt Runtime Packages (Not Bundled as Binaries)

This repository does **not** bundle prebuilt `.ipk` packages or vendor firmware images. The ODU obtains OpenWrt packages directly from official OpenWrt `21.02.7` feeds (`aarch64_generic` / `all`), each governed by its respective open-source license:

- **OpenWrt Base / LuCI / uhttpd / rpcd / fw3 / Dropbear**: GPL-2.0, Apache-2.0, MIT (Dropbear).
- **Asterisk 18.15.1 (`asterisk`, `asterisk-pjsip`, etc.)** *(optional LAN VoIP only)*: **GPL-2.0**.
- **Lua 5.1 / LuaSocket / SQLite3**: MIT (`Lua`/`LuaSocket`), Public Domain (`SQLite3`).

---

## 4. Android Client Dependencies (`android/ODU_Phone/app/build.gradle.kts`)

Built via Gradle; dependency artifacts are resolved by Android Studio / Gradle rather than checked into source control:

- `androidx.core:core-ktx`, `androidx.appcompat`, `androidx.recyclerview`, `com.google.android.material:material`, `org.jetbrains.kotlinx:kotlinx-coroutines-android`, `com.squareup.okhttp3:okhttp`: **Apache License 2.0**.
- `org.linphone:linphone-sdk-android:5.5.48`: **GNU GPL v3** (or commercial license from Belledonne Communications). Any compiled APK distributing `linphone-sdk-android` is subject to GPLv3 compliance requirements.
- `junit:junit:4.13.2`: **Eclipse Public License 1.0 (EPL-1.0)**.
