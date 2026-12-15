#!/bin/sh
# Host Environment Check for Airtel Zyxel NR7002 / AOD4101ZYR Toolkit (Linux / macOS)
set -e

echo "=== Linux/macOS Host Environment Check ==="
if command -v python3 >/dev/null 2>&1; then
    echo "[OK] Python: $(python3 --version) ($(command -v python3))"
else
    echo "[MISS] python3 not found. Install python3 via your package manager." >&2
    exit 1
fi

if command -v ssh >/dev/null 2>&1; then
    echo "[OK] OpenSSH: $(ssh -V 2>&1)"
else
    echo "[MISS] openssh-client not found. Install openssh-client." >&2
    exit 1
fi

TARGET_IP="${1:-192.168.0.1}"
if ping -c 1 -W 2 "$TARGET_IP" >/dev/null 2>&1; then
    echo "[OK] Target $TARGET_IP reachable via ICMP"
else
    echo "[WARN] Target $TARGET_IP did not answer ICMP (connect LAN/PoE Ethernet)"
fi
