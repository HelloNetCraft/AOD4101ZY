"""Main CLI orchestrator (`odu.py`) for Airtel Zyxel NR7002 / AOD4101ZYR."""

from __future__ import annotations

import argparse
import datetime
import getpass
import hashlib
import io
import json
import os
import pathlib
import platform
import shutil
import subprocess
import sys
import tarfile
import time
from typing import Dict, List, Optional, Tuple

from backup.manager import create_backup, rollback_backup
from device.identity import DISCOVERY_SHELL_CMD, TARGET_PROFILE, classify_device, parse_probe_output
from device.ssh_unlock import check_port, enable_lan_ssh
from luci.deployer import check_luci_health, get_luci_manifest, install_luci_via_pc_relay
from network.manager import (
    CORE_DEVICE_MANIFEST,
    check_acs_and_vendor_safety,
    check_cellular_and_routes,
    check_downstream_router_readiness,
    inspect_switch,
)
from odu_manager.transport import OduTransport
from security.redactor import redact_text
from sms.gateway import SMS_GATEWAY_MANIFEST, verify_sms_service


if getattr(sys, "frozen", False) and hasattr(sys, "_MEIPASS"):
    REPO_ROOT = pathlib.Path(getattr(sys, "_MEIPASS"))
    WORK_ROOT: Optional[pathlib.Path] = pathlib.Path(sys.executable).resolve().parent
else:
    REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
    WORK_ROOT = None


def _work_root() -> pathlib.Path:
    return WORK_ROOT if WORK_ROOT is not None else REPO_ROOT


def check_python_version() -> None:
    if sys.version_info < (3, 8):
        raise SystemExit(
            f"ERROR: Python 3.8+ required (detected {platform.python_version()}). "
            "Install Python 3.10+ from https://www.python.org/downloads/."
        )


def _resolve_password(args: argparse.Namespace) -> Optional[str]:
    return getattr(args, "password", None) or os.environ.get("AOD4101ZY_PASSWORD") or os.environ.get("ZYXEL_PASSWORD")


def _transport_from_args(args: argparse.Namespace) -> OduTransport:
    known_hosts = pathlib.Path(args.known_hosts) if args.known_hosts else (_work_root() / "backups" / "known_hosts")
    return OduTransport(
        ip=args.ip,
        user=args.user,
        port=args.ssh_port,
        known_hosts_path=known_hosts,
        strict_host_key=args.strict_host_key,
        password=_resolve_password(args),
    )


def _ensure_ssh_authenticated(tr: OduTransport, args: argparse.Namespace) -> bool:
    """Authenticate cleanly once via key auth or single getpass prompt + SSH_ASKPASS."""
    if tr.password is None:
        probe = tr.run("echo SSH_OK", timeout=8, retries=0, batch_mode=True)
        if probe.returncode == 0 and "SSH_OK" in probe.stdout:
            return True
        if not sys.stdin.isatty():
            print(
                f"ERROR: Password authentication required for {tr.user}@{tr.ip}; pass --password or run interactively.",
                file=sys.stderr,
            )
            return False
        tr.password = getpass.getpass(f"Enter ODU password for {tr.user}@{tr.ip}: ")

    auth_chk = tr.run("echo SSH_OK", timeout=10, retries=0)
    if auth_chk.returncode != 0 or "SSH_OK" not in auth_chk.stdout:
        msg = auth_chk.stderr.strip() or f"SSH authentication failed (rc={auth_chk.returncode})"
        print(f"ERROR: {msg}", file=sys.stderr)
        return False
    return True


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

    http_code, _ = tr.http_probe("/cgi-bin/luci/")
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


def cmd_discover(args: argparse.Namespace, tr: Optional[OduTransport] = None) -> int:
    tr = tr or _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}. Run 'odu.py unlock --apply' first.", file=sys.stderr)
        return 2
    if not _ensure_ssh_authenticated(tr, args):
        return 1
    res = tr.run(DISCOVERY_SHELL_CMD, timeout=15)
    if res.returncode != 0:
        print(f"ERROR: SSH discovery failed: {res.stderr.strip()}", file=sys.stderr)
        return 1
    probe = parse_probe_output(res.stdout)
    cls = classify_device(probe)
    print(json.dumps(cls.to_dict(), indent=2))
    print(f"\nTarget Reference Profile: {TARGET_PROFILE.commercial_model} / {TARGET_PROFILE.device_model} ({TARGET_PROFILE.board_platform})")
    return 0 if cls.deployable else 3


def cmd_backup(args: argparse.Namespace, tr: Optional[OduTransport] = None) -> int:
    tr = tr or _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2
    if not _ensure_ssh_authenticated(tr, args):
        return 1
    summary = create_backup(tr, REPO_ROOT, backups_dir=_work_root() / "backups")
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
        password=_resolve_password(args),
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


def _run_deploy(
    tr: OduTransport,
    args: argparse.Namespace,
    skip_backup: bool = False,
) -> int:
    res_disc = tr.run(DISCOVERY_SHELL_CMD, timeout=15)
    if res_disc.returncode != 0:
        print(f"ERROR: Hardware discovery failed: {res_disc.stderr.strip()}", file=sys.stderr)
        return 1
    cls = classify_device(parse_probe_output(res_disc.stdout))
    if cls.status == "UNSUPPORTED_HARDWARE":
        print(f"REFUSED: {cls.status} -> {cls.reasons}", file=sys.stderr)
        return 3
    if cls.status == "UNTESTED_FIRMWARE" and not getattr(args, "force_untested", False):
        print(f"REFUSED: {cls.status} -> pass --force-untested if verified manually: {cls.reasons}", file=sys.stderr)
        return 3

    manifest = list(CORE_DEVICE_MANIFEST) + list(get_luci_manifest()) + list(SMS_GATEWAY_MANIFEST)

    if not args.apply:
        print(
            json.dumps(
                {
                    "dry_run": True,
                    "classification": cls.status,
                    "file_count": len(manifest),
                    "targets": [dst for _, dst, _ in manifest],
                    "note": "Re-run with '--apply' to back up, upload files with MD5 verification, and enable services.",
                },
                indent=2,
            )
        )
        return 0

    fs_res = tr.run(
        "echo TMPFS=$(mount | grep -q 'tmpfs on /tmp/root' && echo 1 || echo 0); "
        "echo FREE_KB=$(df -Pk /overlay / 2>/dev/null | awk 'NR==2{print $4}')",
        timeout=10,
    )
    use_data_openwrt = "TMPFS=1" in fs_res.stdout
    free_kb = 0
    for ln in fs_res.stdout.splitlines():
        if ln.startswith("FREE_KB="):
            v = ln.split("=", 1)[1].strip()
            free_kb = int(v) if v.isdigit() else 0
    if not use_data_openwrt and free_kb == 0:
        df_res = tr.run("df -Pk /overlay | awk 'NR==2{print $4}'", timeout=10)
        free_kb = int(df_res.stdout.strip() or "0") if df_res.stdout.strip().isdigit() else 0
    if not use_data_openwrt and free_kb < 1024:
        print(f"REFUSED: Insufficient free space on /overlay ({free_kb} KB < 1024 KB).", file=sys.stderr)
        return 4

    if not skip_backup:
        print("[1/5] Creating verified pre-deployment backup...")
        bkp = create_backup(tr, REPO_ROOT, backups_dir=_work_root() / "backups")
        print(f"      Backup verified: {bkp['archive_path']} ({bkp['member_count']} entries)")

    print("[2/5] Capturing read-only AN8855 switch inspection...")
    _ = inspect_switch(tr, REPO_ROOT)

    print("[3/5] Checking & relaying OpenWrt 21.02.7 LuCI + SMS runtime packages...")
    try:
        relay_res = install_luci_via_pc_relay(tr, use_data_openwrt=use_data_openwrt)
        if relay_res.get("installed"):
            print(f"      Installed {len(relay_res['installed'])} OpenWrt packages ({relay_res.get('status')}).")
        else:
            print("      OpenWrt LuCI/SMS runtime packages already present.")
    except Exception as exc:
        print(f"      [!] PC-relay package check skipped ({exc}); continuing with device/opkg setup.")

    print("[4/5] Uploading device, LuCI, and SMS artifacts with MD5 verification...")
    tar_bytes, md5s = _build_tar(manifest)
    if use_data_openwrt:
        prep_up = tr.run(
            "mkdir -p /data/odu_sms && chmod 700 /data/odu_sms && ln -sfn /data/odu_sms /etc/odu_sms && "
            "( [ -f /etc/init.d/odu-openwrt ] && /etc/init.d/odu-openwrt start >/dev/null 2>&1 || true )",
            timeout=15,
        )
        if prep_up.returncode != 0:
            print(f"WARN: Failed preparing /data symlinks: {prep_up.stderr.strip()}", file=sys.stderr)
    md5_checks = " && ".join(f'[ "$(md5sum \'{dst}\' | awk \'{{print $1}}\')" = "{h}" ]' for dst, h in md5s.items())
    res_up = tr.run(f"tar -xf - -C / && {md5_checks}", stdin_bytes=tar_bytes, timeout=60)
    if res_up.returncode != 0:
        print(f"ERROR: Bundle upload/MD5 verification failed: {res_up.stderr.strip()}", file=sys.stderr)
        return 5

    print("[5/5] Applying customisation & enabling available services (detached runner)...")
    deploy_runner_sh = r"""#!/bin/sh
trap '' HUP
export PATH="/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
RC=0

/etc/init.d/universal-cpe enable >/dev/null 2>&1 || true
if ! sh -n /usr/bin/universal_cpe_unlock.sh || ! /usr/bin/universal_cpe_unlock.sh; then
    RC=1
fi

if [ "$RC" = "0" ]; then
    echo "[+] Checking OpenWrt LuCI & SMS runtime components..."
    NEED_OPKG=""
    [ ! -x /usr/sbin/uhttpd ] && NEED_OPKG="$NEED_OPKG uhttpd"
    [ ! -f /usr/lib/uhttpd_ubus.so ] && NEED_OPKG="$NEED_OPKG uhttpd-mod-ubus"
    [ ! -f /www/luci-static/bootstrap/cascade.css ] && NEED_OPKG="$NEED_OPKG luci-theme-bootstrap"
    [ ! -f /www/luci-static/resources/view/status/include/10_system.js ] && NEED_OPKG="$NEED_OPKG luci-mod-status"
    [ ! -f /www/luci-static/resources/view/network/interfaces.js ] && NEED_OPKG="$NEED_OPKG luci-mod-network"
    [ ! -f /www/luci-static/resources/view/system/system.js ] && NEED_OPKG="$NEED_OPKG luci-mod-system luci-mod-admin-full"
    [ ! -e /usr/lib/rpcd/luci.so -a ! -e /usr/libexec/rpcd/luci ] && NEED_OPKG="$NEED_OPKG rpcd-mod-luci"
    [ ! -f /www/cgi-bin/luci ] && NEED_OPKG="$NEED_OPKG luci"
    command -v sqlite3 >/dev/null 2>&1 || NEED_OPKG="$NEED_OPKG sqlite3-cli"
    command -v lua >/dev/null 2>&1 || NEED_OPKG="$NEED_OPKG lua"
    lua -e 'require("nixio")' 2>/dev/null || NEED_OPKG="$NEED_OPKG luci-lib-nixio"
    lua -e 'require("socket"); require("socket.unix")' 2>/dev/null || NEED_OPKG="$NEED_OPKG luasocket"
    lua -e 'require("ubus")' 2>/dev/null || NEED_OPKG="$NEED_OPKG libubus-lua"

    if [ -n "$NEED_OPKG" ] && command -v opkg >/dev/null 2>&1; then
        if (ping -c 1 -W 3 1.1.1.1 >/dev/null 2>&1 || ping -6 -c 1 -W 3 2606:4700:4700::1111 >/dev/null 2>&1) && nslookup downloads.openwrt.org >/dev/null 2>&1; then
            if [ -f /etc/opkg.conf ]; then
                grep -q '^arch all ' /etc/opkg.conf 2>/dev/null || echo 'arch all 1' >> /etc/opkg.conf
                grep -q '^arch noarch ' /etc/opkg.conf 2>/dev/null || echo 'arch noarch 1' >> /etc/opkg.conf
                grep -q 'arch aarch64_generic' /etc/opkg.conf 2>/dev/null || echo 'arch aarch64_generic 15' >> /etc/opkg.conf
            fi
            if [ -f /etc/opkg/distfeeds.conf ] && ! grep -q 'downloads\.openwrt\.org' /etc/opkg/distfeeds.conf 2>/dev/null; then
                cat << 'FEEDEOF' >> /etc/opkg/distfeeds.conf
src/gz openwrt_base https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/base
src/gz openwrt_luci https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/luci
src/gz openwrt_packages https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/packages
FEEDEOF
            fi
            opkg update >/dev/null 2>&1 || true
            mkdir -p /tmp/.odu_cli_ipks
            for pkg in libubus20210630 $NEED_OPKG; do
                if opkg install "$pkg" >/dev/null 2>&1 || opkg install --nodeps --force-overwrite "$pkg" >/dev/null 2>&1; then
                    continue
                fi
                ipk_rel=$(awk -v p="$pkg" '$0=="Package: "p{f=1} f&&/^Filename:/{print $2; exit}' /var/opkg-lists/openwrt_base /var/opkg-lists/openwrt_luci /var/opkg-lists/openwrt_packages 2>/dev/null | head -n 1)
                if [ -n "$ipk_rel" ]; then
                    for feed in base luci packages; do
                        if wget -q -O /tmp/.odu_cli_ipks/p.ipk "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/${feed}/${ipk_rel}" 2>/dev/null || \
                           uclient-fetch -q -O /tmp/.odu_cli_ipks/p.ipk "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/${feed}/${ipk_rel}" 2>/dev/null; then
                            tar -xzOf /tmp/.odu_cli_ipks/p.ipk ./data.tar.gz 2>/dev/null | tar -xzf - -C / 2>/dev/null || true
                            rm -f /tmp/.odu_cli_ipks/p.ipk
                            break
                        fi
                    done
                fi
            done
            rm -rf /tmp/.odu_cli_ipks
            for d in /etc/uci-defaults/00_uhttpd_ubus /etc/uci-defaults/30_luci-* /etc/uci-defaults/50_luci-*; do
                [ -e "$d" ] && /bin/sh "$d" >/dev/null 2>&1 && rm -f "$d" || true
            done
        else
            echo "[!] INFO: Package feed offline/unreachable; skipping opkg install for:$NEED_OPKG"
        fi
    fi

    if [ -x /usr/sbin/uhttpd ] && command -v uci >/dev/null 2>&1 && uci -q get uhttpd.main >/dev/null 2>&1; then
        uci set uhttpd.main.error_page='/cgi-bin/api'
        uci set uhttpd.main.rfc1918_filter='1'
        uci commit uhttpd
        [ -x /usr/bin/web_ports_setup.sh ] && /usr/bin/web_ports_setup.sh </dev/null >/dev/null 2>&1 || true
        rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
        [ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart </dev/null >/dev/null 2>&1 || true
        [ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart </dev/null >/dev/null 2>&1 || true
    else
        echo "[!] INFO: uhttpd/LuCI not installed on this firmware; keeping stock mini_httpd WebUI."
        [ -x /usr/bin/web_ports_setup.sh ] && /usr/bin/web_ports_setup.sh </dev/null >/dev/null 2>&1 || true
    fi

    if command -v lua >/dev/null 2>&1 && command -v sqlite3 >/dev/null 2>&1 && \
       lua -e 'require("nixio"); require("socket.unix"); require("luci.jsonc"); require("ubus")' 2>/dev/null && \
       [ -S /dev/adb_atci_socket ]; then
        lua -e 'package.path="/usr/lib/lua/?.lua;"..package.path; local db=require("odu_sms.db"); db.init(); db.ensure_token()' || true
        /etc/init.d/odu-smsd enable </dev/null >/dev/null 2>&1 || true
        /etc/init.d/odu-smsd restart </dev/null >/dev/null 2>&1 || /etc/init.d/odu-smsd start </dev/null >/dev/null 2>&1 || true
    else
        echo "[!] INFO: SMS runtime deps or /dev/adb_atci_socket absent; core cellular unlock remains active."
    fi
fi

# Persist configuration across reboots on firmware builds using /etc/init.d/1restore + tmpfs /tmp/root
if [ -x /etc/init.d/1restore ] && mount | grep -q 'tmpfs on /tmp/root'; then
    PFILES=""
    for pf in \
        etc/config/uhttpd etc/config/luci etc/config/ucitrack etc/config/rpcd etc/config/dhcp \
        etc/uhttpd.crt etc/uhttpd.key etc/mini_httpd1.conf etc/mini_httpd2.conf \
        etc/shadow etc/universal_cpe.conf etc/odu_sms etc/firewall.user \
        etc/init.d/uhttpd etc/init.d/ucitrack etc/init.d/odu-openwrt etc/init.d/odu-smsd etc/init.d/universal-cpe \
        usr/bin/set_led.sh usr/bin/verify_odu.sh usr/bin/web_ports_setup.sh usr/bin/signal \
        usr/bin/universal_cpe_unlock.sh usr/bin/odu_watchdog.sh usr/bin/clat_hotplug.sh \
        usr/bin/modem_reconnect.sh usr/bin/update_cellular_status.sh usr/bin/mstc_switch_inspect.sh; do
        [ -e "/$pf" ] && PFILES="$PFILES $pf"
    done
    for pf in /etc/rc.d/S*odu* /etc/rc.d/S*uhttpd* /etc/rc.d/S*universal-cpe*; do
        [ -e "$pf" ] && PFILES="$PFILES ${pf#/}"
    done
    [ -n "$PFILES" ] && tar -czf /data/custom_backup.tgz.tmp -C / $PFILES && mv /data/custom_backup.tgz.tmp /data/custom_backup.tgz
fi

printf 'DONE:%s\n' "$RC" > /tmp/.odu_deploy.done.tmp && mv /tmp/.odu_deploy.done.tmp /tmp/.odu_deploy.done
""".lstrip("\n")

    launch_res = tr.run(
        "rm -f /tmp/.odu_deploy.done /tmp/.odu_deploy.done.tmp /tmp/.odu_deploy.log /tmp/.odu_deploy_runner.sh && "
        "cat > /tmp/.odu_deploy_runner.sh && chmod 700 /tmp/.odu_deploy_runner.sh && "
        "sh -n /tmp/.odu_deploy_runner.sh && "
        "(/tmp/.odu_deploy_runner.sh </dev/null >/tmp/.odu_deploy.log 2>&1 &) && echo STARTED",
        stdin_bytes=deploy_runner_sh.encode("utf-8"),
        timeout=30,
        retries=1,
    )
    if launch_res.returncode != 0 or "STARTED" not in launch_res.stdout:
        print(
            f"WARN: Failed to launch detached setup runner ({launch_res.returncode}): {launch_res.stderr.strip()}",
            file=sys.stderr,
        )
        return 6

    final_rc: Optional[int] = None
    bounce_noted = False
    for _ in range(75):
        time.sleep(2)
        try:
            poll_res = tr.run("cat /tmp/.odu_deploy.done 2>/dev/null || echo RUNNING", timeout=10, retries=1)
        except TimeoutError:
            if not bounce_noted:
                print("      [~] Waiting for ODU SSH to recover after transient link/firewall reload...")
                bounce_noted = True
            tr.tcp_probe(getattr(args, "ssh_port", tr.port), timeout=2.0)
            continue

        if poll_res.returncode == 255:
            if not bounce_noted:
                print("      [~] Reconnecting after transient SSH/switch link reset...")
                bounce_noted = True
            tr.tcp_probe(getattr(args, "ssh_port", tr.port), timeout=2.0)
            continue

        if poll_res.returncode == 0:
            for line in poll_res.stdout.splitlines():
                if line.startswith("DONE:"):
                    val = line.split(":", 1)[1].strip()
                    final_rc = int(val) if val.isdigit() else 1
                    break
            if final_rc is not None:
                break

    log_res = tr.run(
        "cat /tmp/.odu_deploy.log 2>/dev/null || true; "
        "rm -f /tmp/.odu_deploy.done /tmp/.odu_deploy.done.tmp /tmp/.odu_deploy_runner.sh",
        timeout=15,
        retries=1,
    )
    if log_res.stdout.strip():
        print(redact_text(log_res.stdout.strip()))

    if final_rc is None:
        print("WARN: Timed out waiting for /tmp/.odu_deploy_runner.sh completion on ODU.", file=sys.stderr)
        return 6
    if final_rc != 0:
        print(f"WARN: Setup runner exited with status {final_rc}. See ODU deploy log above.", file=sys.stderr)
        return 6

    print("Deployment completed successfully.")
    return 0


def cmd_deploy(args: argparse.Namespace, tr: Optional[OduTransport] = None) -> int:
    tr = tr or _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2
    if not _ensure_ssh_authenticated(tr, args):
        return 1
    return _run_deploy(tr, args, skip_backup=False)


def cmd_configure(args: argparse.Namespace, tr: Optional[OduTransport] = None) -> int:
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

    tr = tr or _transport_from_args(args)
    if not _ensure_ssh_authenticated(tr, args):
        return 1
    res = tr.run("cat > /etc/universal_cpe.conf && chmod 644 /etc/universal_cpe.conf && /usr/bin/universal_cpe_unlock.sh", stdin_bytes=conf_text.encode("utf-8"), timeout=90)
    if res.returncode != 0:
        print(f"ERROR: Configure failed: {res.stderr.strip()}", file=sys.stderr)
        return 1
    print("Applied /etc/universal_cpe.conf and executed universal_cpe_unlock.sh.")
    return 0


def cmd_verify(args: argparse.Namespace, tr: Optional[OduTransport] = None) -> int:
    tr = tr or _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2
    if not _ensure_ssh_authenticated(tr, args):
        return 1

    disc = classify_device(parse_probe_output(tr.run(DISCOVERY_SHELL_CMD, timeout=15).stdout))
    net = check_cellular_and_routes(tr)
    router_ready = check_downstream_router_readiness(tr)
    acs = check_acs_and_vendor_safety(tr)
    luci = check_luci_health(tr)
    sms = verify_sms_service(tr)

    report = {
        "device": disc.to_dict(),
        "network_and_cellular": net,
        "downstream_router_readiness": router_ready,
        "acs_and_vendor_safety": acs,
        "luci": luci,
        "sms_gateway": sms,
    }
    print(json.dumps(report, indent=2))
    luci_ok = (not luci["luci_installed"]) or bool(luci["luci_detected"])
    if luci["uhttpd_running"]:
        sms_ok = (not sms["sqlite_db_present"]) or bool(sms["auth_enforced"])
    else:
        sms_ok = (not sms["sqlite_db_present"]) or (
            bool(sms["smsd_running"]) and (bool(sms["auth_enforced"]) or bool(sms.get("cgi_auth_enforced")))
        )
    healthy = (
        disc.deployable
        and acs["cm_executable"]
        and acs["ztr69_executable"]
        and acs["hachi_executable"]
        and luci_ok
        and sms_ok
    )
    return 0 if healthy else 1


def cmd_diagnostics(args: argparse.Namespace, tr: Optional[OduTransport] = None) -> int:
    tr = tr or _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2
    if not _ensure_ssh_authenticated(tr, args):
        return 1

    diag_cmd = (
        "echo '=== OPENWRT & KERNEL ==='; uname -a; cat /etc/openwrt_release 2>/dev/null; "
        "echo '=== INTERFACES & ROUTES ==='; ip addr show; ip route show; ip -6 rule show; ip -6 route show; "
        "echo '=== SWITCH INSPECTION ==='; "
        "swconfig dev switch0 show 2>/dev/null || true; switch an8855 acl get en 2>/dev/null || true; "
        "echo '=== PROCESSES ==='; ps w | grep -E 'uhttpd|mini_httpd|rpcd|dnsmasq|udhcpd|dropbear|odu|cm|ztr69|hachi' | grep -v grep; "
        "echo '=== SMS STATUS ==='; cat /tmp/odu_sms_status.json 2>/dev/null || true; "
        "echo '=== CELLULAR STATUS ==='; cat /tmp/cellular_status.json 2>/dev/null || true"
    )
    res = tr.run(diag_cmd, timeout=30)
    redacted = redact_text(res.stdout)

    out_dir = _work_root() / "diagnostics"
    out_dir.mkdir(parents=True, exist_ok=True)
    ts = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    out_file = out_dir / f"odu_diag_{ts}.txt"
    out_file.write_text(redacted, encoding="utf-8", newline="\n")
    print(f"Redacted diagnostics saved to: {out_file}")
    return 0


def cmd_rollback(args: argparse.Namespace, tr: Optional[OduTransport] = None) -> int:
    tr = tr or _transport_from_args(args)
    if not tr.tcp_probe(args.ssh_port):
        print(f"ERROR: SSH port {args.ssh_port} is closed on {args.ip}.", file=sys.stderr)
        return 2
    if not args.apply:
        res = rollback_backup(
            tr,
            REPO_ROOT,
            pathlib.Path(args.backup),
            remove_sms=args.remove_sms,
            dry_run=True,
        )
        print(json.dumps(res, indent=2))
        print("\n[DRY-RUN] Re-run with '--apply' to restore configuration onto the ODU.")
        return 0
    if not _ensure_ssh_authenticated(tr, args):
        return 1
    res = rollback_backup(
        tr,
        REPO_ROOT,
        pathlib.Path(args.backup),
        remove_sms=args.remove_sms,
        dry_run=False,
    )
    print(json.dumps(res, indent=2))
    return 0


def cmd_auto(args: argparse.Namespace) -> int:
    """Single-session automated end-to-end onboarding (asks password ONCE)."""
    try:
        rev = subprocess.run(
            ["git", "-C", str(REPO_ROOT), "rev-parse", "--short", "HEAD"],
            capture_output=True,
            text=True,
            timeout=3,
        )
        if rev.returncode == 0 and rev.stdout.strip():
            print(f"Toolkit build: {rev.stdout.strip()}")
    except Exception:
        pass
    print("[Step 1/6] Running host & ODU doctor preflight...")
    if cmd_doctor(args) != 0:
        return 1

    tr = _transport_from_args(args)
    ssh_open = tr.tcp_probe(args.ssh_port)
    web_open = tr.tcp_probe(80) or tr.tcp_probe(443)
    if not ssh_open and not web_open:
        print(f"ERROR: ODU at {args.ip} is unreachable on SSH (22) and WebUI (80/443).", file=sys.stderr)
        return 2

    # Ask password ONCE upfront if not already authenticated via key
    if tr.password is None:
        need_pw = not ssh_open
        if ssh_open:
            probe = tr.run("echo SSH_OK", timeout=6, retries=0, batch_mode=True)
            need_pw = not (probe.returncode == 0 and "SSH_OK" in probe.stdout)
        if need_pw:
            if not sys.stdin.isatty():
                print(
                    f"ERROR: Password required for {tr.user}@{tr.ip}; pass --password or run interactively.",
                    file=sys.stderr,
                )
                return 1
            tr.password = getpass.getpass(f"\nEnter ODU admin password ONCE for {tr.user}@{tr.ip}: ")

    print(f"\n[Step 2/6] Checking SSH port {args.ssh_port} on {args.ip}...")
    if not ssh_open:
        if args.dry_run:
            res_u = enable_lan_ssh(ip=args.ip, user=args.user, password=tr.password, dry_run=True)
            print(json.dumps(res_u, indent=2))
        else:
            print("Enabling LAN SSH via stock WebUI (RemMagSSH.cgi)...")
            try:
                res_u = enable_lan_ssh(ip=args.ip, user=args.user, password=tr.password, https=False, dry_run=False)
            except Exception:
                res_u = enable_lan_ssh(ip=args.ip, user=args.user, password=tr.password, https=True, dry_run=False)
            print(json.dumps(res_u, indent=2))
            for _ in range(5):
                if tr.tcp_probe(args.ssh_port):
                    ssh_open = True
                    break
                time.sleep(1)
            if not ssh_open:
                print("ERROR: SSH port did not open after RemMagSSH.cgi submit.", file=sys.stderr)
                return 1
    else:
        print(f"SSH TCP {args.ssh_port} is already OPEN.")

    if args.dry_run:
        args.apply = False
        return _run_deploy(tr, args, skip_backup=False)

    if not _ensure_ssh_authenticated(tr, args):
        return 1

    print("\n[Step 3/6] Inspecting ODU hardware, firmware & existing OpenWrt/SMS/router state...")
    rc_disc = cmd_discover(args, tr=tr)
    if rc_disc != 0:
        return rc_disc

    pre_luci = check_luci_health(tr)
    pre_sms = verify_sms_service(tr)
    pre_rtr = check_downstream_router_readiness(tr)
    missing_items = []
    if not pre_luci.get("luci_detected") or not pre_luci.get("uhttpd_running"):
        missing_items.append("OpenWrt LuCI / uhttpd / Bootstrap theme")
    if not pre_sms.get("smsd_running") or not pre_sms.get("cgi_auth_enforced"):
        missing_items.append("SMS Gateway (odu-smsd / API / LuCI UI)")
    if not pre_rtr.get("udhcpd_running") or not pre_rtr.get("lan_dns_v4_ok") or pre_rtr.get("gre_forward_drops", 0) > 0 or not pre_rtr.get("an8855_acl_disabled"):
        missing_items.append("Downstream router IPv4/DNS/DHCP/GRE_FORWARD fixes")
    if missing_items:
        print(f"  State check: Already unlocked SSH, missing/incomplete -> {', '.join(missing_items)}")
    else:
        print("  State check: Core LuCI, SMS & downstream-router services detected; verifying/syncing latest fixes...")

    if not args.yes and sys.stdin.isatty():
        ans = input(f"\nProceed with verified backup and OpenWrt/SMS customisation on {args.ip}? [y/N]: ").strip().lower()
        if ans not in ("y", "yes"):
            print("Cancelled by user. No device changes were made.")
            return 0

    print("\n[Step 4/6] Creating mandatory local SHA-256 verified backup...")
    rc_bkp = cmd_backup(args, tr=tr)
    if rc_bkp != 0:
        return rc_bkp

    if args.sim != "auto" or args.apn:
        print(f"\n[Step 4b] Configuring SIM/APN mode (sim={args.sim})...")
        cfg_ns = argparse.Namespace(
            sim_mode=args.sim,
            apn=args.apn,
            enable_adb_lan=False,
            apply=True,
        )
        rc_cfg = cmd_configure(cfg_ns, tr=tr)
        if rc_cfg != 0:
            return rc_cfg

    print("\n[Step 5/6] Deploying OpenWrt scripts, LuCI pages, dual-stack & SMS Gateway...")
    dep_ns = argparse.Namespace(apply=True, force_untested=args.force_untested, ssh_port=args.ssh_port)
    rc_dep = _run_deploy(tr, dep_ns, skip_backup=True)
    if rc_dep != 0:
        return rc_dep

    print("\n[Step 6/6] Running end-to-end live verification...")
    rc_ver = cmd_verify(args, tr=tr)
    if rc_ver == 0:
        luci_state = check_luci_health(tr)
        if luci_state.get("luci_detected"):
            print(f"\n  OpenWrt LuCI : http://{args.ip}/  (and https://{args.ip}/)")
            print(f"  SMS Gateway  : http://{args.ip}/cgi-bin/luci/admin/modem/sms")
            print(f"  Airtel WebUI : https://{args.ip}:8443/")
            if args.ip == "192.168.0.1":
                print("  Router Tip   : Using TP-Link downstream? Change TP-Link LAN IP from 192.168.0.1 -> 192.168.1.1 (or 192.168.8.1) to avoid subnet conflict.")
        elif not luci_state.get("luci_installed"):
            print(
                "\nNOTE: Core customisation & SMS daemon are active in stock mini_httpd mode "
                "(uhttpd could not be installed offline). Re-run once cellular/WAN internet is active to enable LuCI."
            )
    return rc_ver


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        prog="odu.py",
        description="Airtel Zyxel NR7002 / AOD4101ZYR OpenWrt Customisation & SMS Toolkit (for educational and research purposes only)",
    )
    ap.add_argument("--ip", default="192.168.0.1", help="ODU LAN IP address (default: 192.168.0.1)")
    ap.add_argument("--user", default="admin", help="SSH/WebUI admin username (default: admin)")
    ap.add_argument("--password", default=None, help="ODU admin password (or prompt once via getpass)")
    ap.add_argument("--ssh-port", type=int, default=22, help="SSH TCP port (default: 22)")
    ap.add_argument("--known-hosts", default=None, help="Custom OpenSSH known_hosts path")
    ap.add_argument("--strict-host-key", action="store_true", help="Require pre-existing host key in known_hosts")

    sub = ap.add_subparsers(dest="command", required=True)
    sub.add_parser("doctor", help="Check host tools, ODU reachability, ports, and SSH fingerprint")
    sub.add_parser("discover", help="Probe ODU hardware/firmware and validate target compatibility")
    sub.add_parser("backup", help="Create and SHA-256 verify a local timestamped backup")

    p_un = sub.add_parser("unlock", help="Enable LAN-only Dropbear SSH via stock RemMagSSH.cgi")
    p_un.add_argument("--https", action="store_true", help="Use HTTPS for stock WebUI")
    p_un.add_argument("--dump-only", action="store_true", help="Inspect form fields without modifying")
    p_un.add_argument("--apply", action="store_true", help="Execute live SSH unlock (default is dry-run)")

    p_dep = sub.add_parser("deploy", help="Deploy verified OpenWrt scripts, LuCI, and SMS Gateway")
    p_dep.add_argument("--force-untested", action="store_true", help="Allow deployment on UNTESTED_FIRMWARE variants")
    p_dep.add_argument("--apply", action="store_true", help="Execute live deployment (default is dry-run)")

    p_cfg = sub.add_parser("configure", help="Write carrier-neutral /etc/universal_cpe.conf settings")
    p_cfg.add_argument("--sim-mode", default="auto", choices=["auto", "1", "0"], help="auto, 1 (physical USIM), or 0 (eSIM)")
    p_cfg.add_argument("--apn", default="", help="Optional APN override")
    p_cfg.add_argument("--enable-adb-lan", action="store_true", help="Enable LAN-only ADB on port 5555")
    p_cfg.add_argument("--apply", action="store_true", help="Apply configuration live (default is dry-run)")

    sub.add_parser("verify", help="Verify SSH, OpenWrt, LuCI, cellular routes, ACS blocks & SMS")
    sub.add_parser("diagnostics", help="Collect redacted hardware, network, switch & SMS diagnostics")

    p_rb = sub.add_parser("rollback", help="Restore backed-up configuration onto ODU")
    p_rb.add_argument("--backup", required=True, help="Path to verified .tar.gz backup archive")
    p_rb.add_argument("--remove-sms", action="store_true", help="Stop/disable odu-smsd during rollback")
    p_rb.add_argument("--apply", action="store_true", help="Execute live rollback (default is dry-run)")

    p_au = sub.add_parser("auto", help="Automated end-to-end onboarding (prompts password ONCE)")
    p_au.add_argument("--sim", default="auto", choices=["auto", "1", "0"], help="SIM slot (auto, 1 USIM, 0 eSIM)")
    p_au.add_argument("--apn", default="", help="Optional APN override")
    p_au.add_argument("--force-untested", action="store_true", help="Allow deployment on UNTESTED_FIRMWARE variants")
    p_au.add_argument("--dry-run", action="store_true", help="Preview deployment without modifying ODU")
    p_au.add_argument("--yes", action="store_true", help="Skip confirmation prompt after hardware check")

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
        "auto": cmd_auto,
    }
    try:
        return dispatch[args.command](args)
    except KeyboardInterrupt:
        print("\nInterrupted.", file=sys.stderr)
        return 130
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
