"""Optional LAN VoIP PBX (Asterisk PJSIP) verification and hardware-limitation metadata."""

from __future__ import annotations

from typing import Dict, List, Tuple

from odu_manager.transport import OduTransport


VOIP_PBX_MANIFEST: List[Tuple[str, str, str]] = [
    ("scripts/device/setup_voip_pbx.sh", "/usr/bin/setup_voip_pbx.sh", "0755"),
    ("scripts/device/asterisk.init", "/etc/init.d/asterisk", "0755"),
]

CELLULAR_VOICE_STATUS = {
    "supported": False,
    "status": "NOT AVAILABLE",
    "reason": (
        "Quectel RG500L-ARS firmware (RG500LARSAAR06A05G4G_OCPU_BNX_20260204_01.200.01.200) and NR7002/AOD4101ZYR "
        "board report +CAVIMS: 0, DATA_ONLY.mcfota, CONFIG_SOUND disabled, no audio DT pinmux, unbound "
        "mt6880-afe-pcm, and compiled-out MIPC voice commands."
    ),
}


def verify_lan_voip(transport: OduTransport) -> Dict[str, object]:
    """Check whether optional Asterisk PJSIP LAN VoIP is installed and running."""
    cmd = (
        "echo AST_BIN=$(command -v asterisk >/dev/null 2>&1 && echo 1 || echo 0); "
        "echo AST_SOCK=$([ -S /var/run/asterisk/asterisk.ctl ] && echo 1 || echo 0); "
        "echo SIP_5060=$(netstat -uln 2>/dev/null | grep -c ':5060 ' || true)"
    )
    res = transport.run(cmd, timeout=10)
    kv = {}
    for line in res.stdout.splitlines():
        if "=" in line:
            k, _, v = line.partition("=")
            kv[k.strip()] = v.strip()

    installed = kv.get("AST_BIN") == "1"
    running = kv.get("AST_SOCK") == "1"
    return {
        "installed": installed,
        "running": running,
        "sip_5060_listening": int(kv.get("SIP_5060", "0") or 0) > 0,
        "local_extensions": ["1001", "1002", "1003", "600 (Echo)", "601 (Tone)"] if installed else [],
        "cellular_voice": CELLULAR_VOICE_STATUS,
    }
