"""Hardware and firmware identity verification for Zyxel NR7002 / AOD4101ZYR."""

from __future__ import annotations

from dataclasses import dataclass, asdict
from typing import Dict, List


@dataclass(frozen=True)
class TargetHardwareProfile:
    commercial_model: str = "Airtel Zyxel NR7002"
    device_model: str = "AOD4101ZYR"
    board_platform: str = "MitraStar F4101"
    soc: str = "MediaTek MT6890 / T750"
    modem: str = "Quectel RG500L-ARS"
    arch: str = "aarch64"
    openwrt_release: str = "21.02.7"
    openwrt_revision: str = "r16847-f8282da11e"
    kernel: str = "5.4.238"
    default_lan_ip: str = "192.168.0.1"


TARGET_PROFILE = TargetHardwareProfile()

INCOMPATIBLE_MODELS = ("RMDU", "JRDU4311", "JODU51741", "JODU52041", "AOD311NK")


@dataclass
class DeviceClassification:
    status: str  # EXACT_MATCH | COMPATIBLE_VARIANT | UNTESTED_FIRMWARE | UNSUPPORTED_HARDWARE
    reasons: List[str]
    detected: Dict[str, str]

    @property
    def deployable(self) -> bool:
        return self.status in ("EXACT_MATCH", "COMPATIBLE_VARIANT")

    def to_dict(self) -> Dict[str, object]:
        return {
            "status": self.status,
            "deployable": self.deployable,
            "reasons": self.reasons,
            "detected": self.detected,
        }


def parse_probe_output(raw: str) -> Dict[str, str]:
    """Parse key=value sections from discovery SSH command output."""
    info: Dict[str, str] = {}
    for line in raw.splitlines():
        line = line.strip()
        if "=" in line and not line.startswith("#"):
            k, _, v = line.partition("=")
            info[k.strip().upper()] = v.strip()
    return info


def classify_device(probe: Dict[str, str]) -> DeviceClassification:
    """Classify discovered ODU hardware and firmware against verified profile."""
    reasons: List[str] = []
    combined = " ".join(probe.values()).upper()

    for bad in INCOMPATIBLE_MODELS:
        if bad in combined:
            reasons.append(f"Detected incompatible ODU model token '{bad}' (refusing cross-model changes).")
            return DeviceClassification("UNSUPPORTED_HARDWARE", reasons, probe)

    arch = probe.get("ARCH", "").lower()
    if arch != "aarch64":
        reasons.append(f"Unsupported CPU architecture '{arch or 'unknown'}' (expected 'aarch64').")
        return DeviceClassification("UNSUPPORTED_HARDWARE", reasons, probe)

    has_ccci = probe.get("HAS_CCCI", "0") == "1"
    has_mipc = probe.get("HAS_MIPC", "0") == "1"
    if not has_ccci or not has_mipc:
        reasons.append(
            f"Missing MediaTek T750 modem IPC stack (HAS_CCCI={has_ccci}, HAS_MIPC={has_mipc})."
        )
        return DeviceClassification("UNSUPPORTED_HARDWARE", reasons, probe)

    model_blob = (
        probe.get("MODEL", "")
        + " "
        + probe.get("RELEASE_VER", "")
        + " "
        + probe.get("BOARD_NAME", "")
        + " "
        + probe.get("OPENWRT_TARGET", "")
    ).upper()
    model_ok = any(
        tok in model_blob
        for tok in ("AOD4101ZY", "NR7002", "F4101", "MT6890", "T750", "EVB6890V1_64_CPE", "GEM6XXX")
    )
    if not model_ok:
        reasons.append(f"Unrecognized board/model string: '{model_blob.strip() or 'empty'}'.")
        return DeviceClassification("UNTESTED_FIRMWARE", reasons, probe)

    owrt_ver = probe.get("OPENWRT_RELEASE", "")
    owrt_rev = probe.get("OPENWRT_REVISION", "")
    kernel = probe.get("KERNEL", "")

    if (
        "21.02.7" in owrt_ver
        and "r16847-f8282da11e" in owrt_rev
        and "5.4.238" in kernel
    ):
        reasons.append("Exact match with verified OpenWrt 21.02.7 (r16847-f8282da11e) / Linux 5.4.238 AOD4101ZYR profile.")
        return DeviceClassification("EXACT_MATCH", reasons, probe)

    if any(v in owrt_ver for v in ("21.02", "19.07")):
        reasons.append(
            f"Compatible F4101/MT6890 variant detected (OpenWrt '{owrt_ver or '?'}', Kernel '{kernel or '?'}'); "
            "verify switch VLANs before applying persistent changes."
        )
        return DeviceClassification("COMPATIBLE_VARIANT", reasons, probe)

    reasons.append(
        f"Hardware matches MT6890/CCCI, but firmware release '{owrt_ver or 'unknown'}' (Kernel '{kernel or 'unknown'}') is untested."
    )
    return DeviceClassification("UNTESTED_FIRMWARE", reasons, probe)


DISCOVERY_SHELL_CMD = (
    "echo ARCH=$(uname -m); "
    "echo KERNEL=$(uname -r); "
    "echo UNAME=$(uname -a | tr '=' ' '); "
    "echo MODEL=$(cat /tmp/sysinfo/model 2>/dev/null | head -n 1); "
    "echo BOARD_NAME=$(cat /tmp/sysinfo/board_name 2>/dev/null | head -n 1); "
    "echo RELEASE_VER=$(grep -m1 '^FIRMWARE_VER=' /etc/device_info /etc/releaseVersion* 2>/dev/null | head -n 1 | cut -d= -f2); "
    "if [ -f /etc/openwrt_release ]; then "
    "  . /etc/openwrt_release 2>/dev/null; "
    "  echo OPENWRT_RELEASE=$DISTRIB_RELEASE; "
    "  echo OPENWRT_REVISION=$DISTRIB_REVISION; "
    "  echo OPENWRT_TARGET=$DISTRIB_TARGET; "
    "fi; "
    "echo HAS_CCCI=$([ -e /dev/ttyCMIPC0 ] && echo 1 || echo 0); "
    "echo HAS_MIPC=$(command -v mipc_wan_cli >/dev/null 2>&1 && echo 1 || echo 0); "
    "echo HAS_UHTTPD=$(command -v uhttpd >/dev/null 2>&1 && echo 1 || echo 0); "
    "echo HAS_SWITCH=$(command -v switch >/dev/null 2>&1 && echo 1 || echo 0); "
    "echo HAS_SWCONFIG=$(command -v swconfig >/dev/null 2>&1 && echo 1 || echo 0); "
    "echo HAS_NAT46=$([ -r /proc/net/nat46/control ] && echo 1 || echo 0); "
    "echo HAS_SMSD=$([ -x /usr/bin/odu-smsd ] && echo 1 || echo 0); "
    "echo HAS_ASTERISK=$(command -v asterisk >/dev/null 2>&1 && echo 1 || echo 0)"
)
