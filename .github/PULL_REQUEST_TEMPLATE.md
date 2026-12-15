## Summary
<!-- Describe your change and exact NR7002 / AOD4101ZYR firmware/hardware tested -->

## Verification Checklist
- [ ] Only NR7002 / AOD4101ZYR / MitraStar F4101 hardware targeted (no cross-model files added).
- [ ] Ran `python -m unittest discover -s tests -v` (all unit, integration, and secret-scan tests pass).
- [ ] No secrets, passwords, serials, phone numbers, IMEI/IMSI/ICCID, backups, or proprietary binaries included.
- [ ] Essential vendor services (`/usr/sbin/cm`, `/usr/bin/ztr69`, `/usr/bin/hachi`) remain preserved.
- [ ] Any hardware behavior claim specifies `VERIFIED ON HARDWARE` vs `VERIFIED IN SOFTWARE TESTS`.
