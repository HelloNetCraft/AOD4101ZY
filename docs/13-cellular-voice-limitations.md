# 13 — Cellular Voice Limitations (**NOT AVAILABLE**)

> **Status Summary:** **Cellular PSTN / VoLTE calling through the ODU's SIM is NOT AVAILABLE** in the verified NR7002 / AOD4101ZYR hardware and modem firmware configuration. **Do not claim cellular voice works merely because SMS over IMS works or AT commands parse.**

---

## Direct Hardware, Kernel & Modem Firmware Evidence

Inspected firmware on target Quectel RG500L-ARS module:
`RG500LARSAAR06A05G4G_OCPU_BNX_20260204_01.200.01.200`

| Investigation Layer | Observed Result | Meaning |
|---|---|---|
| **Modem IMS Voice (`AT+CAVIMS?`)** | Returns `+CAVIMS: 0` persistently across SIM toggles (`CEMODE=3`/`1`, `AT+CAVIMS=1`, `--ims_set_config 3`, LTE `RAT 3` + `CFUN=4->1`). | Modem registers IMS solely for SMSoIP (`+CIREG: 2,1,5`), never VoLTE voice. |
| **Modem Configuration File** | Contains `DATA_ONLY.mcfota` (no voice MCFG/IMS voice audio profile). | Carrier/vendor modem image is built for data + SMS only. |
| **Modem AT Voice/Audio Commands** | `AT+CLIP?` returns `+CME ERROR: 842`; documented RG500L PCM/audio commands (`+QDAI`, `+QAUDMOD`, `+QPCMV`, `+QEEC`, `+QMIC`) are absent (`ERROR` / `+CME ERROR: 100`). | PCM digital audio routing is disabled/excluded in this modem firmware. |
| **Linux Kernel Sound Stack** | `# CONFIG_SOUND is not set`, zero `snd_*` symbols in `/proc/kallsyms`, no `/dev/snd*`, no `/proc/asound`. | No ALSA or ASoC audio subsystem exists in the host kernel. |
| **SoC Device Tree & Pinmux** | `mt6880-afe-pcm@11210000` is unbound; zero audio pinmux groups configured in F4101 DTB. | Board DT does not wire host AFE PCM/I2S pins to an audio codec/host bridge. |
| **CCCI Audio Devices** | `/dev/ccci_raw_audio` (`0x7e411000`) & `/dev/ttyCMIPC12` uninitialized (`NONE_OPEN`). | No host-to-DSP speech/PCM ringbuffer session is opened by userland or kernel. |
| **Host Modem CLI (`mipc_wan_cli`)** | Disassembly/execution confirms call/speech options route to `usage()`. | MediaTek vendor MIPC CLI compiled without voice call handlers. |
| **Host AT Daemon (`atcid`)** | Audio file descriptor remains uninitialized (`-1`). | No bidirectional audio bridge exists between `atcid` and the host. |

---

## Requirements for Any Future Cellular Voice Research

Enabling real cellular PSTN voice (even with an external Android phone as RTP endpoint) would require **all** of the following unavailable prerequisites:
1. A verified **voice-enabled** RG500L-ARS MBN/MCFG/firmware image supporting `AT+CAVIMS: 1` and PCM/CCCI speech frame export (`DATA_ONLY.mcfota` replaced).
2. Carrier IMS VoLTE voice provisioning on the SIM + network side.
3. Board-level verification of physical PCM traces (or exposed CCCI speech channel) between MT6890 and the baseband.
4. Rebuilt Linux kernel (`CONFIG_SOUND=y`, MediaTek AFE/CCCI PCM drivers) and a matching Asterisk `chan_alsa` / userspace RTP-to-PCM bridge.

Until those hardware/firmware prerequisites exist, this repository honestly classifies cellular PSTN calling as **NOT AVAILABLE**.
