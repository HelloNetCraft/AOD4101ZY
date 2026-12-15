"""Main CLI orchestrator (`odu.py`) for Airtel Zyxel NR7002 / AOD4101ZYR."""

from __future__ import annotations

import argparse
import datetime
import hashlib
import io
import json
import os
import pathlib
import platform
import shutil
import sys
import tarfile
from typing import Dict, List, Optional, Tuple

from backup.manager import create_backup, rollback_backup
from device.identity import DISCOVERY_SHELL_CMD, TARGET_PROFILE, classify_device, parse_probe_output
from device.ssh_unlock import check_port, enable_lan_ssh
from luci.deployer import check_luci_health, get_luci_manifest
from network.manager import (
    CORE_DEVICE_MANIFEST,
    check_acs_and_vendor_safety,
    check_cellular_and_routes,
    inspect_switch,
)
from odu_manager.transport import OduTransport
from security.redactor import redact_text
from sms.gateway import SMS_GATEWAY_MANIFEST, verify_sms_service
from voip.pbx import CELLULAR_VOICE_STATUS, VOIP_PBX_MANIFEST, verify_lan_voip


REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]


def check_python_version() -> None:
    if sys.version_info < (3, 8):
        raise SystemExit(
            f"ERROR: Python 3.8+ required (detected {platform.python_version()}). "
            "Install Python 3.10+ from https://www.python.org/downloads/."
        )


def _transport_from_args(args: argparse.Namespace) -> OduTransport:
    known_hosts = pathlib.Path(args.known_hosts) if args.known_hosts else (REPO_ROOT / "backups" / "known_hosts")
    return OduTransport(
        ip=args.ip,
        user=args.user,
        port=args.ssh_port,
        known_hosts_path=known_hosts,
        strict_host_key=args.strict_host_key,
    )


def _build_tar(manifest: List[Tuple[str, str, str]]) -> Tuple[bytes, Dict[str, str]]:
    buf = io.BytesIO()
    md5s: Dict[str, str] = {}
    with tarfile.open(fileobj=buf, mode="w") as tf:
        for rel_src, dst, mode in manifest:
            src_path = REPO_ROOT / rel_src
            if not src_path.is_file():
                raise FileNotFoundError(f"Missing packaged artifact: {src_path}")
            raw = src_path.read_bytes().replace(b"\r\n", b"\n")
            md5s[dst] = hashlib.md5(raw).hexdigest()
            ti = tarfile.TarInfo(name=dst.lstrip("/"))
            ti.size = len(raw)
            ti.mode = int(mode, 8)
            tf.addfile(ti, io.BytesIO(raw))
    return buf.getvalue(), md5s


def cmd_doctor(args: argparse.Namespace) -> int:
    print("=== Host & ODU Preflight Doctor ===")
    print(f"OS           : {platform.system()} {platform.release()} ({platform.machine()})")
    print(f"Python       : {platform.python_version()} ({sys.executable})")

    ssh_bin = shutil.which("ssh")
    print(f"OpenSSH (ssh): {'OK -> ' + ssh_bin if ssh_bin else 'MISSING (install OpenSSH client)'}")
    ok_host = bool(ssh_bin)

    tr = _transport_from_args(args)
    print(f"\nProbing target ODU at {args.ip}:")
    ports = {}
    for port, label in ((22, "SSH"), (23, "Telnet"), (80, "HTTP"), (443, "HTTPS"), (8443, "Airtel-HTTPS"), (5555, "ADB")):
        up = tr.tcp_probe(port)
        ports[port] = up
        print(f"  TCP {port:4d} ({label:12s}): {'OPEN' if up else 'CLOSED'}")

    http_code, http_body = tr.http_probe("/cgi-bin/luci/")
    print(f"  HTTP /cgi-bin/luci/ : status={http_code}")
    if ports[22]:
        fp = tr.host_key_fingerprint()
        print(f"  SSH Host Key        : {fp or 'unavailable'}")
        try:
            res = tr.run("echo SSH_OK", timeout=8, retries=0, batch_mode=True)
            print(f"  SSH Auth Test       : {'OK (key/agent auth)' if res.returncode == 0 else 'OPEN (password auth required)'}")
        except TimeoutError:
            print("  SSH Auth Test       : TIMEOUT")

    return 0 if ok_host else 1


def cmd_discover(args: argparse.Namespace) -> int:
    tr = _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}. Run 'odu.py unlock --apply' first.", file=sys.stderr)
        return 2
    res = tr.run(DISCOVERY_SHELL_CMD, timeout=15)
    if res.returncode != 0:
        print(f"ERROR: SSH discovery failed: {res.stderr.strip()}", file=sys.stderr)
        return 1
    probe = parse_probe_output(res.stdout)
    cls = classify_device(probe)
    print(json.dumps(cls.to_dict(), indent=2))
    print(f"\nTarget Reference Profile: {TARGET_PROFILE.commercial_model} / {TARGET_PROFILE.device_model} ({TARGET_PROFILE.board_platform})")
    return 0 if cls.deployable else 3


def cmd_backup(args: argparse.Namespace) -> int:
    tr = _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2
    summary = create_backup(tr, REPO_ROOT)
    print(json.dumps(summary, indent=2))
    return 0


def cmd_unlock(args: argparse.Namespace) -> int:
    dry_run = not args.apply
    if not dry_run and not args.dump_only and check_port(args.ip, 22)[0]:
        print("INFO: SSH port 22 is already OPEN on target ODU.")
        return 0
    result = enable_lan_ssh(
        ip=args.ip,
        user=args.user,
        password=args.password,
        port=args.ssh_port,
        interface="LAN",
        https=args.https,
        dump_only=args.dump_only,
        dry_run=dry_run,
    )
    print(json.dumps(result, indent=2))
    if dry_run:
        print("\n[DRY-RUN] Re-run with '--apply' to perform stock WebUI LAN SSH unlock.")
        return 0
    return 0 if result.get("ssh_open") or result.get("dump_only") else 1


def cmd_deploy(args: argparse.Namespace) -> int:
    tr = _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2

    res_disc = tr.run(DISCOVERY_SHELL_CMD, timeout=15)
    if res_disc.returncode != 0:
        print(f"ERROR: Hardware discovery failed: {res_disc.stderr.strip()}", file=sys.stderr)
        return 1
    cls = classify_device(parse_probe_output(res_disc.stdout))
    if cls.status == "UNSUPPORTED_HARDWARE":
        print(f"REFUSED: {cls.status} -> {cls.reasons}", file=sys.stderr)
        return 3
    if cls.status == "UNTESTED_FIRMWARE" and not args.force_untested:
        print(f"REFUSED: {cls.status} -> pass --force-untested if verified manually: {cls.reasons}", file=sys.stderr)
        return 3

    manifest = list(CORE_DEVICE_MANIFEST) + list(get_luci_manifest(include_voip=args.with_voip)) + list(SMS_GATEWAY_MANIFEST)
    if args.with_voip:
        manifest.extend(VOIP_PBX_MANIFEST)

    if not args.apply:
        print(
            json.dumps(
                {
                    "dry_run": True,
                    "classification": cls.status,
                    "include_voip": args.with_voip,
                    "file_count": len(manifest),
                    "targets": [dst for _, dst, _ in manifest],
                    "note": "Re-run with '--apply' to back up, upload files with MD5 verification, and enable services.",
                },
                indent=2,
            )
        )
        return 0

    df_res = tr.run("df -Pk /overlay | awk 'NR==2{print $4}'", timeout=10)
    free_kb = int(df_res.stdout.strip() or "0") if df_res.stdout.strip().isdigit() else 0
    if free_kb < 1024:
        print(f"REFUSED: Insufficient free space on /overlay ({free_kb} KB < 1024 KB).", file=sys.stderr)
        return 4

    print("[1/4] Creating verified pre-deployment backup...")
    bkp = create_backup(tr, REPO_ROOT)
    print(f"      Backup verified: {bkp['archive_path']} ({bkp['member_count']} entries)")

    print("[2/4] Capturing read-only AN8855 switch inspection...")
    _ = inspect_switch(tr, REPO_ROOT)

    print("[3/4] Uploading device, LuCI, and SMS artifacts with MD5 verification...")
    tar_bytes, md5s = _build_tar(manifest)
    md5_checks = " && ".join(f'[ "$(md5sum \'{dst}\' | awk \'{{print $1}}\')" = "{h}" ]' for dst, h in md5s.items())
    res_up = tr.run(f"tar -xf - -C / && {md5_checks}", stdin_bytes=tar_bytes, timeout=60)
    if res_up.returncode != 0:
        print(f"ERROR: Bundle upload/MD5 verification failed: {res_up.stderr.strip()}", file=sys.stderr)
        return 5

    print("[4/4] Enabling services safely (uhttpd error_page, universal-cpe, odu-smsd)...")
    setup_cmd = (
        "uci set uhttpd.main.error_page='/cgi-bin/api' && uci set uhttpd.main.rfc1918_filter='1' && uci commit uhttpd; "
        "rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*; "
        "/etc/init.d/rpcd restart >/dev/null 2>&1 || true; "
        "/etc/init.d/uhttpd restart >/dev/null 2>&1 || true; "
        "/etc/init.d/universal-cpe enable >/dev/null 2>&1 || true; "
        "/etc/init.d/odu-smsd enable >/dev/null 2>&1 || true; "
        "/etc/init.d/odu-smsd restart >/dev/null 2>&1 || true; "
        "/usr/bin/universal_cpe_unlock.sh"
    )
    res_setup = tr.run(setup_cmd, timeout=90)
    if res_setup.returncode != 0:
        print(f"WARN: Setup command returned {res_setup.returncode}: {res_setup.stderr.strip()}", file=sys.stderr)
        return 6

    print("Deployment completed successfully.")
    return 0


def cmd_configure(args: argparse.Namespace) -> int:
    conf_lines = [
        "# Generated by AOD4101ZY odu.py configure",
        f"USE_USIM={args.sim_mode}",
        f"APN_OVERRIDE={args.apn or ''}",
        f"ENABLE_ADB_LAN={1 if args.enable_adb_lan else 0}",
        "DISABLE_SCD_REBOOT=1",
        "START_WATCHDOG=1",
    ]
    conf_text = "\n".join(conf_lines) + "\n"
    if not args.apply:
        print(json.dumps({"dry_run": True, "target": "/etc/universal_cpe.conf", "content": conf_lines}, indent=2))
        print("\n[DRY-RUN] Re-run with '--apply' to write /etc/universal_cpe.conf and reload customisation script.")
        return 0

    tr = _transport_from_args(args)
    res = tr.run("cat > /etc/universal_cpe.conf && chmod 644 /etc/universal_cpe.conf && /usr/bin/universal_cpe_unlock.sh", stdin_bytes=conf_text.encode("utf-8"), timeout=90)
    if res.returncode != 0:
        print(f"ERROR: Configure failed: {res.stderr.strip()}", file=sys.stderr)
        return 1
    print("Applied /etc/universal_cpe.conf and executed universal_cpe_unlock.sh.")
    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    tr = _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2

    disc = classify_device(parse_probe_output(tr.run(DISCOVERY_SHELL_CMD, timeout=15).stdout))
    net = check_cellular_and_routes(tr)
    acs = check_acs_and_vendor_safety(tr)
    luci = check_luci_health(tr)
    sms = verify_sms_service(tr)
    voip = verify_lan_voip(tr)

    report = {
        "device": disc.to_dict(),
        "network_and_cellular": net,
        "acs_and_vendor_safety": acs,
        "luci": luci,
        "sms_gateway": sms,
        "lan_voip": voip,
        "cellular_voice": CELLULAR_VOICE_STATUS,
    }
    print(json.dumps(report, indent=2))
    healthy = (
        disc.deployable
        and acs["cm_executable"]
        and acs["ztr69_executable"]
        and acs["hachi_executable"]
        and luci["luci_detected"]
        and sms["auth_enforced"]
    )
    return 0 if healthy else 1


def cmd_diagnostics(args: argparse.Namespace) -> int:
    tr = _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2

    diag_cmd = (
        "echo '=== OPENWRT & KERNEL ==='; uname -a; cat /etc/openwrt_release 2>/dev/null; "
        "echo '=== INTERFACES & ROUTES ==='; ip addr show; ip route show; ip -6 rule show; ip -6 route show; "
        "echo '=== SWITCH INSPECTION ==='; "
        "swconfig dev switch0 show 2>/dev/null || true; switch an8855 acl get en 2>/dev/null || true; "
        "echo '=== PROCESSES ==='; ps w | grep -E 'uhttpd|mini_httpd|rpcd|dnsmasq|udhcpd|dropbear|odu|cm|ztr69|hachi|asterisk' | grep -v grep; "
        "echo '=== SMS STATUS ==='; cat /tmp/odu_sms_status.json 2>/dev/null || true; "
        "echo '=== CELLULAR STATUS ==='; cat /tmp/cellular_status.json 2>/dev/null || true"
    )
    res = tr.run(diag_cmd, timeout=30)
    redacted = redact_text(res.stdout)

    out_dir = REPO_ROOT / "diagnostics"
    out_dir.mkdir(parents=True, exist_ok=True)
    ts = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    out_file = out_dir / f"odu_diag_{ts}.txt"
    out_file.write_text(redacted, encoding="utf-8", newline="\n")
    print(f"Redacted diagnostics saved to: {out_file}")
    return 0


def cmd_rollback(args: argparse.Namespace) -> int:
    tr = _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2
    res = rollback_backup(
        tr,
        REPO_ROOT,
        pathlib.Path(args.backup),
        remove_sms=args.remove_sms,
        remove_voip=args.remove_voip,
        dry_run=not args.apply,
    )
    print(json.dumps(res, indent=2))
    if not args.apply:
        print("\n[DRY-RUN] Re-run with '--apply' to restore configuration onto the ODU.")
    return 0


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        prog="odu.py",
        description="Airtel Zyxel NR7002 / AOD4101ZYR OpenWrt Customisation, SMS & LAN VoIP Toolkit",
    )
    ap.add_argument("--ip", default="192.168.0.1", help="ODU LAN IP address (default: 192.168.0.1)")
    ap.add_argument("--user", default="admin", help="SSH/WebUI admin username (default: admin)")
    ap.add_argument("--ssh-port", type=int, default=22, help="SSH TCP port (default: 22)")
    ap.add_argument("--known-hosts", default=None, help="Custom OpenSSH known_hosts path")
    ap.add_argument("--strict-host-key", action="store_true", help="Require pre-existing host key in known_hosts")

    sub = ap.add_subparsers(dest="command", required=True)
    sub.add_parser("doctor", help="Check host tools, ODU reachability, ports, and SSH fingerprint")
    sub.add_parser("discover", help="Probe ODU hardware/firmware and validate target compatibility")
    sub.add_parser("backup", help="Create and SHA-256 verify a local timestamped backup")

    p_un = sub.add_parser("unlock", help="Enable LAN-only Dropbear SSH via stock RemMagSSH.cgi")
    p_un.add_argument("--password", help="WebUI admin password (prompted securely if omitted)")
    p_un.add_argument("--https", action="store_true", help="Use HTTPS for stock WebUI")
    p_un.add_argument("--dump-only", action="store_true", help="Inspect form fields without modifying")
    p_un.add_argument("--apply", action="store_true", help="Execute live SSH unlock (default is dry-run)")

    p_dep = sub.add_parser("deploy", help="Deploy verified OpenWrt scripts, LuCI, SMS (and optional VoIP)")
    p_dep.add_argument("--with-voip", action="store_true", help="Include optional LAN Asterisk VoIP PBX scripts & UI")
    p_dep.add_argument("--force-untested", action="store_true", help="Allow deployment on UNTESTED_FIRMWARE variants")
    p_dep.add_argument("--apply", action="store_true", help="Execute live deployment (default is dry-run)")

    p_cfg = sub.add_parser("configure", help="Write carrier-neutral /etc/universal_cpe.conf settings")
    p_cfg.add_argument("--sim-mode", default="auto", choices=["auto", "1", "0"], help="auto, 1 (physical USIM), or 0 (eSIM)")
    p_cfg.add_argument("--apn", default="", help="Optional APN override")
    p_cfg.add_argument("--enable-adb-lan", action="store_true", help="Enable LAN-only ADB on port 5555")
    p_cfg.add_argument("--apply", action="store_true", help="Apply configuration live (default is dry-run)")

    sub.add_parser("verify", help="Verify SSH, OpenWrt, LuCI, cellular routes, ACS blocks, SMS & VoIP")
    sub.add_parser("diagnostics", help="Collect redacted hardware, network, switch & SMS diagnostics")

    p_rb = sub.add_parser("rollback", help="Restore backed-up configuration onto ODU")
    p_rb.add_argument("--backup", required=True, help="Path to verified .tar.gz backup archive")
    p_rb.add_argument("--remove-sms", action="store_true", help="Stop/disable odu-smsd during rollback")
    p_rb.add_argument("--remove-voip", action="store_true", help="Stop/disable Asterisk during rollback")
    p_rb.add_argument("--apply", action="store_true", help="Execute live rollback (default is dry-run)")

    return ap


def main(argv: Optional[List[str]] = None) -> int:
    check_python_version()
    ap = build_parser()
    args = ap.parse_args(argv)
    dispatch = {
        "doctor": cmd_doctor,
        "discover": cmd_discover,
        "backup": cmd_backup,
        "unlock": cmd_unlock,
        "deploy": cmd_deploy,
        "configure": cmd_configure,
        "verify": cmd_verify,
        "diagnostics": cmd_diagnostics,
        "rollback": cmd_rollback,
    }
    try:
        return dispatch[args.command](args)
    except KeyboardInterrupt:
        print("\nInterrupted.", file=sys.stderr)
        return 130
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
