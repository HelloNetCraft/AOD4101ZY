"""Cellular, 464XLAT, AN8855 switch inspection, and ACS security checks."""

from __future__ import annotations

import pathlib
from typing import Dict, List

from odu_manager.transport import OduTransport


CORE_DEVICE_MANIFEST = [
    ("scripts/device/core/universal_cpe_unlock.sh", "/usr/bin/universal_cpe_unlock.sh", "0755"),
    ("scripts/device/core/set_led.sh", "/usr/bin/set_led.sh", "0755"),
    ("scripts/device/core/odu_watchdog.sh", "/usr/bin/odu_watchdog.sh", "0755"),
    ("scripts/device/core/verify_odu.sh", "/usr/bin/verify_odu.sh", "0755"),
    ("scripts/device/core/web_ports_setup.sh", "/usr/bin/web_ports_setup.sh", "0755"),
    ("scripts/device/core/signal", "/usr/bin/signal", "0755"),
    ("scripts/device/core/universal-cpe", "/etc/init.d/universal-cpe", "0755"),
    ("scripts/device/network/clat_hotplug.sh", "/usr/bin/clat_hotplug.sh", "0755"),
    ("scripts/device/network/modem_reconnect.sh", "/usr/bin/modem_reconnect.sh", "0755"),
    ("scripts/device/network/update_cellular_status.sh", "/usr/bin/update_cellular_status.sh", "0755"),
    ("scripts/device/network/mstc_switch_inspect.sh", "/usr/bin/mstc_switch_inspect.sh", "0755"),
]


def inspect_switch(transport: OduTransport, repo_root: pathlib.Path) -> str:
    """Run read-only AN8855 / swconfig inspection without modifying VLANs."""
    local_script = repo_root / "scripts" / "device" / "network" / "mstc_switch_inspect.sh"
    script_bytes = local_script.read_bytes().replace(b"\r\n", b"\n")
    res = transport.run(
        "sh -s /tmp/.odu_sw_inspect.txt >/dev/null 2>&1 && cat /tmp/.odu_sw_inspect.txt; rm -f /tmp/.odu_sw_inspect.txt",
        stdin_bytes=script_bytes,
        timeout=25,
    )
    return res.stdout.strip()


def check_acs_and_vendor_safety(transport: OduTransport) -> Dict[str, object]:
    """Verify cm, ztr69, and hachi remain executable while ACS/TR-069 traffic is blocked."""
    cmd = (
        "for b in /usr/sbin/cm /usr/bin/ztr69 /usr/bin/hachi; do "
        "  echo EXEC_$(basename $b)=$([ -x $b ] && echo 1 || echo 0); "
        "done; "
        "echo FW_OUT_7547=$(iptables -S OUTPUT 2>/dev/null | grep -c 'dport 7547' || true); "
        "echo FW_WAN_7547=$(iptables -S INPUT 2>/dev/null | grep -c 'dport 7547' || true); "
        "echo SINKHOLE_DNS=$(cat /tmp/dnsmasq_localhost.conf /etc/config/dhcp 2>/dev/null | grep -c 'airtelbroadband.in' || true)"
    )
    res = transport.run(cmd, timeout=15)
    out: Dict[str, str] = {}
    for line in res.stdout.splitlines():
        if "=" in line:
            k, _, v = line.partition("=")
            out[k.strip()] = v.strip()
    return {
        "cm_executable": out.get("EXEC_cm") == "1",
        "ztr69_executable": out.get("EXEC_ztr69") == "1",
        "hachi_executable": out.get("EXEC_hachi") == "1",
        "tr069_blocked_fw": int(out.get("FW_OUT_7547", "0") or 0) > 0,
        "acs_sinkhole_entries": int(out.get("SINKHOLE_DNS", "0") or 0),
    }


def check_cellular_and_routes(transport: OduTransport) -> Dict[str, object]:
    """Check dynamic ccmni* WAN, 464-clatd, DNS, and live dual-stack connectivity."""
    cmd = (
        "WAN=$(for i in $(seq 0 20); do ip addr show dev ccmni$i scope global 2>/dev/null | grep -q inet && echo ccmni$i && break; done); "
        "echo ACTIVE_CCMNI=${WAN:-none}; "
        "echo HAS_CLAT=$(ip link show dev 464-clatd >/dev/null 2>&1 && echo 1 || echo 0); "
        "echo V4_DEF=$(ip route show default 2>/dev/null | head -n 1); "
        "echo V6_DEF=$(ip -6 route show default 2>/dev/null | head -n 1); "
        "echo PING_V4=$(ping -c 1 -W 3 1.1.1.1 >/dev/null 2>&1 && echo 1 || echo 0); "
        "echo PING_V6=$(ping -6 -c 1 -W 3 2606:4700:4700::1111 >/dev/null 2>&1 && echo 1 || echo 0); "
        "echo DNS_OK=$(nslookup cloudflare.com 127.0.0.1 >/dev/null 2>&1 && echo 1 || echo 0)"
    )
    res = transport.run(cmd, timeout=25)
    kv: Dict[str, str] = {}
    for line in res.stdout.splitlines():
        if "=" in line:
            k, _, v = line.partition("=")
            kv[k.strip()] = v.strip()
    return {
        "active_ccmni": kv.get("ACTIVE_CCMNI", "none"),
        "has_464_clatd": kv.get("HAS_CLAT") == "1",
        "ipv4_default_route": kv.get("V4_DEF", ""),
        "ipv6_default_route": kv.get("V6_DEF", ""),
        "ipv4_ping_ok": kv.get("PING_V4") == "1",
        "ipv6_ping_ok": kv.get("PING_V6") == "1",
        "dns_ok": kv.get("DNS_OK") == "1",
    }


def check_downstream_router_readiness(transport: OduTransport) -> Dict[str, object]:
    """Verify LAN DHCPv4, IPv4 DNS resolution, GRE_FORWARD clearing, and AN8855 ACL status for downstream routers."""
    cmd = (
        "echo UDHCPD_UP=$(pidof udhcpd >/dev/null 2>&1 && echo 1 || echo 0); "
        "echo DNSMASQ_UP=$(pidof dnsmasq >/dev/null 2>&1 && echo 1 || echo 0); "
        "echo GRE_DROPS=$(iptables -S GRE_FORWARD 2>/dev/null | grep -c DROP || echo 0); "
        "echo AN8855_ACL=$(command -v switch >/dev/null 2>&1 && switch an8855 acl get en 2>/dev/null | tr '\n' ' ' || echo unavailable); "
        "echo LAN_DNS_V4=$(nslookup -type=A cloudflare.com 127.0.0.1 >/dev/null 2>&1 && echo 1 || echo 0); "
        "echo RP_FILTER_BR0=$(cat /proc/sys/net/ipv4/conf/br0/rp_filter 2>/dev/null || echo -1); "
        "echo IP_FWD=$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null || echo 0)"
    )
    res = transport.run(cmd, timeout=15)
    kv: Dict[str, str] = {}
    for line in res.stdout.splitlines():
        if "=" in line:
            k, _, v = line.partition("=")
            kv[k.strip()] = v.strip()
    acl_txt = kv.get("AN8855_ACL", "").lower()
    acl_disabled = ("disable" in acl_txt) or ("unavailable" in acl_txt) or (not acl_txt)
    return {
        "udhcpd_running": kv.get("UDHCPD_UP") == "1",
        "dnsmasq_running": kv.get("DNSMASQ_UP") == "1",
        "gre_forward_drops": int(kv.get("GRE_DROPS", "0") or 0),
        "an8855_acl_disabled": acl_disabled,
        "lan_dns_v4_ok": kv.get("LAN_DNS_V4") == "1",
        "rp_filter_br0": kv.get("RP_FILTER_BR0", ""),
        "ip_forward": kv.get("IP_FWD") == "1",
    }
