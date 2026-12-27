"""LuCI dashboard widgets and Modem Band Manager / Cell Lock / SMS views manifest."""

from __future__ import annotations

import hashlib
import ssl
import urllib.request
from typing import Dict, List, Set, Tuple

from odu_manager.transport import OduTransport


OPENWRT_21_02_7_FEEDS = (
    ("base", "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/base"),
    ("luci", "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/luci"),
    ("packages", "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/packages"),
)


def install_luci_via_pc_relay(transport: OduTransport, use_data_openwrt: bool = False) -> Dict[str, object]:
    """Ensure full OpenWrt 21.02.7 LuCI + SMS Lua/SQLite stack is installed via PC relay."""
    chk_cmd = (
        "[ -x /usr/sbin/uhttpd ] && [ -f /usr/lib/uhttpd_ubus.so ] && "
        "[ -f /www/luci-static/bootstrap/cascade.css ] && "
        "[ -f /usr/lib/lua/luci/view/themes/bootstrap/header.htm ] && "
        "[ -f /www/luci-static/resources/view/status/include/10_system.js ] && "
        "[ -f /www/luci-static/resources/view/network/interfaces.js ] && "
        "[ -f /www/luci-static/resources/view/system/system.js ] && "
        "[ -e /usr/lib/rpcd/luci.so -o -e /usr/libexec/rpcd/luci ] && "
        "command -v sqlite3 >/dev/null 2>&1 && command -v lua >/dev/null 2>&1 && "
        "lua -e 'require(\"nixio\"); require(\"socket.unix\"); require(\"ubus\")' >/dev/null 2>&1 && "
        "echo LUCI_COMPLETE || echo LUCI_INCOMPLETE"
    )
    chk = transport.run(chk_cmd, timeout=15)
    if "LUCI_INCOMPLETE" not in chk.stdout:
        return {"status": "already_complete", "installed": []}

    have_res = transport.run(
        "ls /lib/libubus.so* /lib/libblobmsg_json.so* /lib/libustream-ssl.so* /www/cgi-bin/luci /usr/sbin/uhttpd /www/luci-static/bootstrap/cascade.css /usr/bin/sqlite3 /usr/bin/lua 2>/dev/null || true",
        timeout=10,
    )
    have_txt = have_res.stdout

    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE

    pkg_meta: Dict[str, Dict[str, object]] = {}
    for _, feed_url in OPENWRT_21_02_7_FEEDS:
        req = urllib.request.Request(f"{feed_url}/Packages", headers={"User-Agent": "AOD4101ZY-Toolkit/1.0"})
        with urllib.request.urlopen(req, context=ctx, timeout=20) as resp:
            raw_idx = resp.read().decode("utf-8", errors="replace")
        for stanza in raw_idx.split("\n\n"):
            pkg_name = filename = sha256 = ""
            deps: List[str] = []
            for ln in stanza.splitlines():
                if ln.startswith("Package:"):
                    pkg_name = ln.split(":", 1)[1].strip()
                elif ln.startswith("Filename:"):
                    filename = ln.split(":", 1)[1].strip()
                elif ln.startswith("SHA256sum:"):
                    sha256 = ln.split(":", 1)[1].strip().lower()
                elif ln.startswith("Depends:"):
                    raw_d = ln.split(":", 1)[1].strip()
                    for tok in raw_d.split(","):
                        d_clean = tok.strip().split("(", 1)[0].strip()
                        if d_clean and d_clean not in ("libc", "kernel"):
                            deps.append(d_clean)
            if pkg_name and filename and sha256 and pkg_name not in pkg_meta:
                pkg_meta[pkg_name] = {"feed": feed_url, "file": filename, "sha": sha256, "deps": deps}

    skip: Set[str] = {"libc", "kernel", "firewall", "lua", "liblua5.1.5", "rpcd"}
    if "libubus.so" in have_txt:
        for k in list(pkg_meta):
            if k.startswith("libubus") and k != "libubus-lua":
                skip.add(k)
    if "libblobmsg_json.so" in have_txt:
        for k in list(pkg_meta):
            if k.startswith("libblobmsg-json"):
                skip.add(k)
    if "libustream-ssl.so" in have_txt:
        for k in list(pkg_meta):
            if k.startswith("libustream-openssl") or k.startswith("libustream-wolfssl"):
                skip.add(k)
    if "/www/cgi-bin/luci" in have_txt:
        skip.add("luci-base")

    roots = [
        "libubus20210630",
        "uhttpd",
        "uhttpd-mod-ubus",
        "uhttpd-mod-lua",
        "cgi-io",
        "rpcd-mod-file",
        "rpcd-mod-iwinfo",
        "rpcd-mod-luci",
        "rpcd-mod-rrdns",
        "luci-theme-bootstrap",
        "luci-mod-status",
        "luci-mod-network",
        "luci-mod-system",
        "luci-mod-admin-full",
        "luci-proto-ipv6",
        "luci-app-firewall",
        "sqlite3-cli",
        "lua",
        "luci-lib-nixio",
        "luasocket",
        "libubus-lua",
    ]
    visited: Set[str] = set()
    order: List[str] = []

    def visit(pkg: str) -> None:
        if pkg in visited or pkg in skip or pkg.startswith("kmod-") or pkg not in pkg_meta:
            return
        visited.add(pkg)
        for dep in pkg_meta[pkg]["deps"]:  # type: ignore[attr-defined]
            visit(dep)
        order.append(pkg)

    for root_pkg in roots:
        visit(root_pkg)

    if not order:
        return {"status": "nothing_to_install", "installed": []}

    transport.run("rm -rf /tmp/.odu_ipks && mkdir -p /tmp/.odu_ipks", timeout=10)
    fnames: List[str] = []
    for pkg in order:
        meta = pkg_meta[pkg]
        url = f"{meta['feed']}/{meta['file']}"
        req = urllib.request.Request(url, headers={"User-Agent": "AOD4101ZY-Toolkit/1.0"})
        with urllib.request.urlopen(req, context=ctx, timeout=30) as resp:
            raw_ipk = resp.read()
        actual_sha = hashlib.sha256(raw_ipk).hexdigest().lower()
        if actual_sha != meta["sha"]:
            raise RuntimeError(f"SHA-256 mismatch downloading {meta['file']}")
        fname = str(meta["file"]).rsplit("/", 1)[-1]
        up = transport.run(f"cat > '/tmp/.odu_ipks/{fname}'", stdin_bytes=raw_ipk, timeout=35)
        if up.returncode != 0:
            raise RuntimeError(f"Failed uploading {fname} to ODU: {up.stderr.strip()}")
        fnames.append(fname)

    order_bytes = ("\n".join(fnames) + "\n").encode("utf-8")
    transport.run("cat > /tmp/.odu_ipks/order.txt", stdin_bytes=order_bytes, timeout=10)

    if use_data_openwrt:
        inst_cmd = r"""
: > /tmp/.odu_opkg.log
mkdir -p /data/openwrt /data/odu_sms
chmod 700 /data/odu_sms
ln -sfn /data/odu_sms /etc/odu_sms
for f in $(cat /tmp/.odu_ipks/order.txt); do
    [ -f "/tmp/.odu_ipks/$f" ] || continue
    mkdir -p /tmp/.odu_ext
    tar -xzOf "/tmp/.odu_ipks/$f" ./data.tar.gz 2>>/tmp/.odu_opkg.log | tar -xzf - -C /tmp/.odu_ext 2>>/tmp/.odu_opkg.log || true
    [ -d /tmp/.odu_ext/etc ] && cp -af /tmp/.odu_ext/etc/. /etc/ 2>/dev/null || true
    rm -rf /tmp/.odu_ext/etc
    cp -af /tmp/.odu_ext/. /data/openwrt/ 2>/dev/null || true
    rm -rf /tmp/.odu_ext
done
cat << 'EOF_OPENWRT_INIT' > /etc/init.d/odu-openwrt
#!/bin/sh /etc/rc.common
START=11
STOP=90
link_tree() {
    for d in /data/openwrt/usr/lib/lua /data/openwrt/usr/share/luci /data/openwrt/usr/share/libiwinfo /data/openwrt/usr/libexec/rpcd /data/openwrt/www/luci-static; do
        dst="/${d#/data/openwrt/}"
        if [ -e "$d" ] && [ ! -e "$dst" ]; then
            mkdir -p "$(dirname "$dst")"
            ln -sfn "$d" "$dst"
        fi
    done
    for src_dir in /data/openwrt/lib /data/openwrt/sbin /data/openwrt/usr/bin /data/openwrt/usr/sbin /data/openwrt/usr/lib /data/openwrt/usr/lib/rpcd /data/openwrt/usr/libexec /data/openwrt/usr/share/rpcd/acl.d /data/openwrt/usr/share/acl.d /data/openwrt/www /data/openwrt/www/cgi-bin; do
        [ -d "$src_dir" ] || continue
        dst_dir="/${src_dir#/data/openwrt/}"
        mkdir -p "$dst_dir"
        for f in "$src_dir"/*; do
            [ -e "$f" ] || [ -L "$f" ] || continue
            base=$(basename "$f")
            [ -d "$f" ] && [ ! -L "$f" ] && continue
            if [ ! -e "$dst_dir/$base" ] || [ -L "$dst_dir/$base" ]; then
                ln -sfn "$f" "$dst_dir/$base"
            fi
        done
    done
    mkdir -p /data/odu_sms
    chmod 700 /data/odu_sms
    [ ! -e /etc/odu_sms ] || [ -L /etc/odu_sms ] && ln -sfn /data/odu_sms /etc/odu_sms
}
start() {
    link_tree
    mkdir -p /tmp/luci-modulecache
}
EOF_OPENWRT_INIT
chmod 755 /etc/init.d/odu-openwrt
/etc/init.d/odu-openwrt enable
/etc/init.d/odu-openwrt start
for d in /etc/uci-defaults/00_uhttpd_ubus /etc/uci-defaults/30_luci-* /etc/uci-defaults/50_luci-*; do
    [ -e "$d" ] && /bin/sh "$d" >/dev/null 2>&1 && rm -f "$d" || true
done
rm -rf /tmp/.odu_ipks
if [ -x /usr/sbin/uhttpd ] && [ -f /usr/lib/uhttpd_ubus.so ] && [ -f /www/luci-static/bootstrap/cascade.css ]; then
    echo LUCI_STACK_OK
else
    echo LUCI_STACK_PARTIAL
    tail -n 15 /tmp/.odu_opkg.log 2>/dev/null || true
fi
""".strip()
    else:
        inst_cmd = r"""
: > /tmp/.odu_opkg.log
for f in $(cat /tmp/.odu_ipks/order.txt); do
    [ -f "/tmp/.odu_ipks/$f" ] || continue
    if command -v opkg >/dev/null 2>&1; then
        opkg install --nodeps --force-overwrite "/tmp/.odu_ipks/$f" >>/tmp/.odu_opkg.log 2>&1 && continue
    fi
    tar -xzOf "/tmp/.odu_ipks/$f" ./data.tar.gz 2>>/tmp/.odu_opkg.log | tar -xzf - -C / 2>>/tmp/.odu_opkg.log || true
done
for d in /etc/uci-defaults/00_uhttpd_ubus /etc/uci-defaults/30_luci-* /etc/uci-defaults/50_luci-*; do
    [ -e "$d" ] && /bin/sh "$d" >/dev/null 2>&1 && rm -f "$d" || true
done
rm -rf /tmp/.odu_ipks
if [ -x /usr/sbin/uhttpd ] && [ -f /usr/lib/uhttpd_ubus.so ] && [ -f /www/luci-static/bootstrap/cascade.css ]; then
    echo LUCI_STACK_OK
else
    echo LUCI_STACK_PARTIAL
    tail -n 15 /tmp/.odu_opkg.log 2>/dev/null || true
fi
""".strip()

    res_inst = transport.run(inst_cmd, timeout=150)
    return {
        "status": "ok" if "LUCI_STACK_OK" in res_inst.stdout else "partial",
        "installed": order,
        "output": res_inst.stdout.strip(),
    }


def get_luci_manifest() -> List[Tuple[str, str, str]]:
    return [
        ("scripts/device/luci/18_cpu.js", "/www/luci-static/resources/view/status/include/18_cpu.js", "0644"),
        ("scripts/device/luci/27_temperature.js", "/www/luci-static/resources/view/status/include/27_temperature.js", "0644"),
        ("scripts/device/luci/35_cellular.js", "/www/luci-static/resources/view/status/include/35_cellular.js", "0644"),
        ("scripts/device/luci/bandmanager.js", "/www/luci-static/resources/view/modem/bandmanager.js", "0644"),
        ("scripts/device/luci/celllock.js", "/www/luci-static/resources/view/modem/celllock.js", "0644"),
        ("scripts/device/luci/sms.js", "/www/luci-static/resources/view/modem/sms.js", "0644"),
        ("scripts/device/luci/luci-app-bandmanager.json", "/usr/share/rpcd/acl.d/luci-app-bandmanager.json", "0644"),
        ("scripts/device/luci/luci-app-odu-sms.json", "/usr/share/rpcd/acl.d/luci-app-odu-sms.json", "0644"),
        ("scripts/device/luci/luci-mod-modem.json", "/usr/share/luci/menu.d/luci-mod-modem.json", "0644"),
    ]


def check_luci_health(transport: OduTransport) -> Dict[str, object]:
    http_code, http_body = transport.http_probe("/cgi-bin/luci/", https=False)
    https_code, _ = transport.http_probe("/cgi-bin/luci/", https=True)
    res_srv = transport.run(
        "echo HAS_UHTTPD=$([ -x /usr/sbin/uhttpd ] && echo 1 || echo 0); "
        "echo UHTTPD=$(pidof uhttpd >/dev/null 2>&1 && echo 1 || echo 0); "
        "echo RPCD=$(pidof rpcd >/dev/null 2>&1 && echo 1 || echo 0); "
        "echo PORT_8443=$(netstat -tuln 2>/dev/null | grep -c ':8443 ' || true)",
        timeout=10,
    )
    kv = {}
    for line in res_srv.stdout.splitlines():
        if "=" in line:
            k, _, v = line.partition("=")
            kv[k.strip()] = v.strip()
    luci_ok = http_code in (200, 403) and ("LuCI" in http_body or "luci" in http_body.lower())
    has_uhttpd = kv.get("HAS_UHTTPD") == "1" or luci_ok
    return {
        "luci_installed": has_uhttpd,
        "web_mode": "openwrt_uhttpd" if has_uhttpd else "stock_mini_httpd",
        "uhttpd_running": kv.get("UHTTPD") == "1",
        "rpcd_running": kv.get("RPCD") == "1",
        "luci_http_status": http_code,
        "luci_https_status": https_code,
        "luci_detected": luci_ok,
        "vendor_8443_listening": int(kv.get("PORT_8443", "0") or 0) > 0,
    }
