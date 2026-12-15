# 01 — Hardware & Software Compatibility Profile

## Verified Hardware Baseline

| Component | Target Specification | Verification Status |
|---|---|---|
| Commercial / Vendor Model | **Airtel Zyxel NR7002** / **AOD4101ZYR** | **VERIFIED ON HARDWARE** |
| Board / OEM Platform | **MitraStar F4101** | **VERIFIED ON HARDWARE** |
| Application SoC | **MediaTek MT6890 / T750** (Quad-Core ARM Cortex-A55 @ 2.0 GHz) | **VERIFIED ON HARDWARE** |
| CPU Architecture | ARM64 (`aarch64`) | **VERIFIED ON HARDWARE** |
| Cellular Baseband | **Quectel RG500L-ARS** (MOLY RTOS DSP over CCCI) | **VERIFIED ON HARDWARE** |
| Modem Firmware Audited | `RG500LARSAAR06A05G4G_OCPU_BNX_20260204_01.200.01.200` | **VERIFIED ON HARDWARE** |
| Cellular Network Interfaces | `ccmni0`–`ccmni20` (dynamic detection via global IPv6/IPv4) | **VERIFIED ON HARDWARE** |
| Modem Control Interface | `/usr/bin/mipc_wan_cli`, `/dev/ttyCMIPC0..20`, `/dev/adb_atci_socket` (`atcid`) | **VERIFIED ON HARDWARE** |
| Ethernet Switch | **Airoha AN8855** (`2.5GbE` PoE port -> `eth0` -> `br0`) | **VERIFIED ON HARDWARE** |
| OpenWrt OS / Revision | **OpenWrt 21.02.7** (`r16847-f8282da11e`) / Vendor `AOD4101ZYR_1.5` | **VERIFIED ON HARDWARE** |
| Linux Kernel | `5.4.238` | **VERIFIED ON HARDWARE** |
| Wi-Fi Hardware | None (`iwinfo` absent; wired PoE ODU) | **VERIFIED ON HARDWARE** |
| Cellular Voice / PCM Codec | **NOT AVAILABLE** (No ALSA `/dev/snd`, `+CAVIMS: 0`, unbound AFE) | **UNSUPPORTED (PROVEN ON HARDWARE)** |

---

## Compatibility Boundaries & Classification

`odu.py discover` checks `ARCH`, `HAS_CCCI`, `HAS_MIPC`, `MODEL`/`BOARD_NAME`/`RELEASE_VER`, `OPENWRT_RELEASE`, and `KERNEL` and assigns one of four statuses:

1. **`EXACT_MATCH`**: `NR7002 / AOD4101ZYR / MitraStar F4101` running `aarch64`, `/dev/ttyCMIPC0`, `mipc_wan_cli`, OpenWrt `21.02.7` (`r16847-f8282da11e`), Kernel `5.4.238`. Full deployment supported.
2. **`COMPATIBLE_VARIANT`**: Matching `F4101` / `AOD4101ZY` / `MT6890` / `aarch64` / CCCI hardware running OpenWrt `19.07` or another `21.02.x` build. Read-only switch inspection is required before changing network rules.
3. **`UNTESTED_FIRMWARE`**: Matching `MT6890` + CCCI board/SoC with an unrecognized firmware version. `odu.py deploy` halts unless `--force-untested` is passed after manual inspection.
4. **`UNSUPPORTED_HARDWARE`**: Any non-`aarch64` board, missing CCCI/MIPC stack, or distinct ODU platform (`RMDU`/`JRDU4311`, `JODU51741`, `JODU52041`, `AOD311NK`). Deployment is strictly blocked.

---

## Verified RF Front-End & Band Support (`AT+EPBSEH`)

Live baseband queries on `AOD4101ZYR_1.5` established:

- **Supported 5G NR Bands:** `n1`, `n3`, `n40`, `n78` (`000000050000008000002000`). **Sub-1 GHz `n28` RF filter is absent** on the F4101 board.
- **Supported 4G LTE Bands:** `B1`, `B3`, `B40` (`0000000500000080`). `B5`/`B8` reject with `+CME ERROR: 100` on audited firmware.
- **Supported UMTS / GSM:** UMTS `B1, B5, B8` (`00000091`); GSM `B2, B8` (`00000082`).
- **Critical `AT+EPBSEH` Syntax Quirk:** Must omit leading commas (`AT+EPBSEH="gsm","umts","lte","nr"`). Sending `AT+EPBSEH=,"umts",...` returns `+CME ERROR: 100`.
