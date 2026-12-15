# Support & Bug Reporting

Before opening an issue:

1. Confirm your hardware matches [Hardware Compatibility](docs/01-hardware-compatibility.md) (**Zyxel NR7002 / AOD4101ZYR / MitraStar F4101 / MediaTek MT6890 / RG500L-ARS**).
2. Review [Troubleshooting](docs/14-troubleshooting.md) and [FAQ](docs/15-faq.md).
3. Run diagnostics safely on your PC (automatically redacted before saving):
   ```sh
   python odu.py doctor
   python odu.py discover
   python odu.py verify
   python odu.py diagnostics
   ```
4. Inspect the generated file in `diagnostics/` and double-check no personal phone numbers or passwords remain before attaching excerpts to an issue.
5. Note: **Cellular PSTN voice calling** through the SIM is **NOT AVAILABLE** on the verified firmware/hardware (see [Cellular Voice Limitations](docs/13-cellular-voice-limitations.md)).
