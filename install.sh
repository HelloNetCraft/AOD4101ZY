#!/bin/sh
# Linux/macOS Launcher for Airtel Zyxel NR7002 / AOD4101ZYR OpenWrt Toolkit
set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

sh "$SCRIPT_DIR/scripts/linux/check_env.sh" "192.168.0.1"

if [ "$#" -gt 0 ]; then
    exec python3 "$SCRIPT_DIR/odu.py" "$@"
fi

echo ""
echo "Usage: ./install.sh <command> [options]"
echo "Recommended workflow:"
echo "  1. python3 odu.py doctor"
echo "  2. python3 odu.py unlock --apply      # if SSH port 22 is closed"
echo "  3. python3 odu.py discover"
echo "  4. python3 odu.py backup"
echo "  5. python3 odu.py deploy              # dry-run preview"
echo "  6. python3 odu.py deploy --apply      # live deployment"
echo "  7. python3 odu.py verify"
