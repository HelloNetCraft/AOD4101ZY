#!/bin/sh
# Linux/macOS Launcher for Airtel Zyxel NR7002 / AOD4101ZYR OpenWrt Toolkit
set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$REPO_ROOT"

sh "$SCRIPT_DIR/check_env.sh" "192.168.0.1"

if [ "$#" -gt 0 ]; then
    exec python3 "$REPO_ROOT/odu.py" "$@"
fi

echo ""
echo "Usage: ./scripts/linux/install.sh <command> [options]"
echo "For educational and research purposes only."
echo "Recommended workflow:"
echo "  1. python3 odu.py doctor"
echo "  2. python3 odu.py unlock --apply      # if SSH port 22 is closed"
echo "  3. python3 odu.py discover"
echo "  4. python3 odu.py backup"
echo "  5. python3 odu.py deploy              # dry-run preview"
echo "  6. python3 odu.py deploy --apply      # live deployment"
echo "  7. python3 odu.py verify"
