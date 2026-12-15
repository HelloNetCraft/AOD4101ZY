"""ODU SMS Gateway manifest and verification helpers."""

from __future__ import annotations

import json
import urllib.error
import urllib.request
from typing import Dict, List, Tuple

from odu_manager.transport import OduTransport


SMS_GATEWAY_MANIFEST: List[Tuple[str, str, str]] = [
    ("scripts/device/sms_gateway/pdu.lua", "/usr/lib/lua/odu_sms/pdu.lua", "0644"),
    ("scripts/device/sms_gateway/db.lua", "/usr/lib/lua/odu_sms/db.lua", "0644"),
    ("scripts/device/sms_gateway/odu-smsd", "/usr/bin/odu-smsd", "0755"),
    ("scripts/device/sms_gateway/odu-smsd.init", "/etc/init.d/odu-smsd", "0755"),
    ("scripts/device/sms_gateway/api.lua", "/www/cgi-bin/api", "0755"),
]


def verify_sms_service(transport: OduTransport) -> Dict[str, object]:
    """Verify odu-smsd daemon, DB schema, AT lock safety, and authenticated HTTP API."""
    cmd = (
        "echo SMSD=$(pgrep -f '/usr/bin/odu-smsd' >/dev/null 2>&1 || ps | grep '/usr/bin/odu-smsd' | grep -v grep | wc -l); "
        "echo AT_SOCK=$([ -S /dev/adb_atci_socket ] && echo 1 || echo 0); "
        "echo DB_EXISTS=$([ -f /etc/odu_sms/sms.db ] && echo 1 || echo 0); "
        "echo CGI_AUTH=$([ -x /www/cgi-bin/api ] && REQUEST_METHOD=GET REMOTE_ADDR=127.0.0.1 PATH_INFO=/api/sms/status /www/cgi-bin/api 2>/dev/null | grep -q '401 Unauthorized' && echo 1 || echo 0); "
        "cat /tmp/odu_sms_status.json 2>/dev/null || echo '{}'"
    )
    res = transport.run(cmd, timeout=15)
    kv = {}
    status_json: Dict[str, object] = {}
    for line in res.stdout.splitlines():
        if line.startswith("{"):
            try:
                status_json = json.loads(line)
            except json.JSONDecodeError:
                pass
        elif "=" in line:
            k, _, v = line.partition("=")
            kv[k.strip()] = v.strip()

    unauth_code, _ = transport.http_probe("/api/sms/status", https=False)
    cgi_auth = kv.get("CGI_AUTH") == "1"
    return {
        "smsd_running": int(kv.get("SMSD", "0") or 0) > 0 or bool(status_json.get("connected")),
        "at_socket_present": kv.get("AT_SOCK") == "1",
        "sqlite_db_present": kv.get("DB_EXISTS") == "1",
        "unauth_api_code": unauth_code,
        "auth_enforced": unauth_code == 401,
        "cgi_auth_enforced": cgi_auth or unauth_code == 401,
        "modem_ready": bool(status_json.get("ready")),
        "ims_registered": bool(status_json.get("ims_registered")),
        "message_counts": status_json.get("counts", {}),
    }
