"""LuCI dashboard widgets and Modem Band Manager / Cell Lock / SMS views manifest."""

from __future__ import annotations

from typing import Dict, List, Tuple

from odu_manager.transport import OduTransport


def get_luci_manifest(include_voip: bool = False) -> List[Tuple[str, str, str]]:
    manifest = [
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
    if include_voip:
        manifest.append(("scripts/device/luci/voip.js", "/www/luci-static/resources/view/modem/voip.js", "0644"))
    return manifest


def check_luci_health(transport: OduTransport) -> Dict[str, object]:
    http_code, http_body = transport.http_probe("/cgi-bin/luci/", https=False)
    https_code, https_body = transport.http_probe("/cgi-bin/luci/", https=True)
    vendor_code, _ = transport.http_probe("/cgi-bin/login.cgi", https=True)
    # Note: vendor moved to :8443 when web_ports_setup ran; probe :8443 cleanly
    res_srv = transport.run(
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
    return {
        "uhttpd_running": kv.get("UHTTPD") == "1",
        "rpcd_running": kv.get("RPCD") == "1",
        "luci_http_status": http_code,
        "luci_https_status": https_code,
        "luci_detected": luci_ok,
        "vendor_8443_listening": int(kv.get("PORT_8443", "0") or 0) > 0,
    }
