"""Secret redaction for diagnostics and repository privacy scanning."""

from __future__ import annotations

import pathlib
import re
from typing import Dict, List, Tuple

# Order matters: apply Bearer/LuCI and structured key=value rules cleanly.
REDACTION_RULES: List[Tuple[re.Pattern, str]] = [
    # Device serials / factory default passwords (e.g., AZYOD...)
    (re.compile(r"\bAZYOD[A-Z0-9]{6,}\b"), "[REDACTED_SERIAL]"),
    # Bearer / LuCI authorization tokens first before generic Authorization header rule
    (re.compile(r"(?i)\b(Bearer|LuCI)\s+[0-9A-Za-z._-]{8,}"), r"\1 [REDACTED_TOKEN]"),
    # API tokens, SIP secrets, generic password assignments
    (
        re.compile(
            r"(?i)(\b(?:api[_-]?token|sip[_-]?password|password|secret|authorization)\b\s*[:=]\s*['\"]?)([^\s'\",;}]+)"
        ),
        r"\1[REDACTED]",
    ),
    # Cellular hardware / subscriber identifiers
    (re.compile(r"(?i)(\+?(?:CGSN|GSN|IMEI)\s*[:=]?\s*[\"']?)(\d{14,17})"), r"\1[REDACTED_IMEI]"),
    (re.compile(r"(?i)(\+?(?:CIMI|IMSI)\s*[:=]?\s*[\"']?)(\d{14,16})"), r"\1[REDACTED_IMSI]"),
    (re.compile(r"(?i)(\+?(?:QCCID|ICCID)\s*[:=]?\s*[\"']?)(89\d{16,20}[0-9A-Za-z]?)"), r"\1[REDACTED_ICCID]"),
    (re.compile(r"\b89\d{17,20}\b"), "[REDACTED_ICCID]"),
    # Carrier global IPv6 prefixes & addresses (e.g., 2409:..., 2401:...), excluding public DNSv6 resolvers
    (
        re.compile(r"\b(?!2606:4700:4700::1111\b)(?!2405:200:800::11\b)(2[0-9a-fA-F]{3}:[0-9a-fA-F:]{4,})(/\d{1,3})?"),
        r"[REDACTED_GLOBAL_V6]\2",
    ),
    # Personal E.164 phone numbers (10-15 digits with +country code, skip +910000000000 placeholder)
    (re.compile(r"(?<!\d)\+(?!910{10}\b)(?!15550100\b)[1-9]\d{9,14}(?!\d)"), "[REDACTED_PHONE]"),
    # Hardware MAC addresses (preserve 00:00:00:00:00:00 and ff:ff:ff:ff:ff:ff)
    (
        re.compile(r"(?i)\b(?!(?:00:){5}00\b)(?!(?:ff:){5}ff\b)(?:[0-9a-f]{2}:){5}[0-9a-f]{2}\b"),
        "[REDACTED_MAC]",
    ),
    # SSH private key blocks
    (
        re.compile(
            r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----"
        ),
        "[REDACTED_PRIVATE_KEY]",
    ),
]

# Secret patterns that must NEVER appear inside tracked repository files.
FORBIDDEN_REPO_PATTERNS: List[Tuple[str, re.Pattern]] = [
    ("Zyxel device serial/password (AZYOD...)", re.compile(r"\bAZYOD[A-Z0-9]{6,}\b")),
    ("Hardcoded non-empty DEFAULT_PASSWORD", re.compile(r"DEFAULT_PASSWORD\s*=\s*['\"][^'\"]+['\"]")),
    ("GitHub Token", re.compile(r"\bgh[pousr]_[A-Za-z0-9_]{20,}\b")),
    ("Private Key Header", re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")),
    ("Local Windows user profile path", re.compile(r"(?i)[A-Z]:\\\\Users\\\\[A-Za-z0-9_.-]+\\\\")),
    ("Real MSISDN (+91 non-placeholder)", re.compile(r"(?<!\d)\+91(?!0{10}\b)[6-9]\d{9}(?!\d)")),
    ("ICCID literal", re.compile(r"\b8991\d{15,17}\b")),
]


def redact_text(text: str) -> str:
    """Redact credentials, subscriber IDs, phone numbers, and global carrier IPs."""
    out = text
    for pattern, repl in REDACTION_RULES:
        out = pattern.sub(repl, out)
    return out


def scan_repository_secrets(repo_root: pathlib.Path) -> List[Dict[str, str]]:
    """Scan non-ignored repository source files for accidental secrets."""
    findings: List[Dict[str, str]] = []
    skip_dirs = {".git", "backups", "logs", "diagnostics", "__pycache__", ".gradle", "build"}
    skip_exts = {".png", ".jpg", ".ico", ".apk", ".tar", ".gz", ".jar", ".so", ".db"}

    for path in repo_root.rglob("*"):
        if not path.is_file():
            continue
        if any(part in skip_dirs for part in path.parts):
            continue
        if path.suffix.lower() in skip_exts:
            continue
        # Allow redactor unit tests & redactor itself to define test patterns without false positives
        rel = path.relative_to(repo_root).as_posix()
        if rel in ("src/security/redactor.py", "tests/unit/test_security.py"):
            continue
        try:
            content = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for label, pat in FORBIDDEN_REPO_PATTERNS:
            for match in pat.finditer(content):
                line_no = content[: match.start()].count("\n") + 1
                findings.append({"file": rel, "line": str(line_no), "rule": label})
    return findings
