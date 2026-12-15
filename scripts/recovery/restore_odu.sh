#!/bin/sh
# ==============================================================================
# Safe Rollback & Config Restoration Script for Airtel Zyxel NR7002 / AOD4101ZYR
# Usage: restore_odu.sh /tmp/odu_restore.tar.gz [--remove-sms] [--remove-voip]
# ==============================================================================
set -e

ARCHIVE="$1"
[ -n "$ARCHIVE" ] && [ -f "$ARCHIVE" ] || {
    echo "Usage: $0 <backup_archive.tar.gz> [--remove-sms] [--remove-voip]" >&2
    exit 1
}

REMOVE_SMS=0
REMOVE_VOIP=0
shift || true
for arg in "$@"; do
    case "$arg" in
        --remove-sms) REMOVE_SMS=1 ;;
        --remove-voip) REMOVE_VOIP=1 ;;
    esac
done

echo "[+] Stopping toolkit services..."
if [ -x /etc/init.d/universal-cpe ]; then
    /etc/init.d/universal-cpe stop 2>/dev/null || true
    /etc/init.d/universal-cpe disable 2>/dev/null || true
fi
rm -f /var/run/odu_watchdog.pid /var/run/universal_cpe_unlock.lock

if [ "$REMOVE_VOIP" = "1" ] && [ -x /etc/init.d/asterisk ]; then
    /etc/init.d/asterisk stop 2>/dev/null || true
    /etc/init.d/asterisk disable 2>/dev/null || true
fi

if [ "$REMOVE_SMS" = "1" ] && [ -x /etc/init.d/odu-smsd ]; then
    /etc/init.d/odu-smsd stop 2>/dev/null || true
    /etc/init.d/odu-smsd disable 2>/dev/null || true
fi

TMPDIR="/tmp/odu_restore_$$"
rm -rf "$TMPDIR"
mkdir -p "$TMPDIR"
tar -xzf "$ARCHIVE" -C "$TMPDIR"

BACKUP_FILES=$(find "$TMPDIR" -maxdepth 2 -name files -type d | head -n 1)
[ -d "$BACKUP_FILES" ] || {
    echo "ERROR: Invalid backup archive structure (missing files/ directory)" >&2
    rm -rf "$TMPDIR"
    exit 1
}

echo "[+] Restoring UCI configuration files..."
if [ -d "$BACKUP_FILES/etc/config" ]; then
    cp -af "$BACKUP_FILES"/etc/config/* /etc/config/ 2>/dev/null || true
fi

for f in /etc/rc.local /etc/resolv.conf /etc/dnsmasq.conf /etc/udhcpd.conf /etc/firewall.user; do
    [ -f "$BACKUP_FILES$f" ] && cp -af "$BACKUP_FILES$f" "$f"
done

for s in /usr/bin/SET_APLockingData.sh /usr/script/greMonitorAgent.sh /usr/script/greTryToDoAgent.sh; do
    if [ -f "$BACKUP_FILES$s" ]; then
        cp -af "$BACKUP_FILES$s" "$s"
        chmod 755 "$s"
    fi
done

if [ -f "$BACKUP_FILES/etc/releaseVersion" ] && [ -f /etc/releaseVersion.disabled ]; then
    mv /etc/releaseVersion.disabled /etc/releaseVersion 2>/dev/null || true
fi

# Re-enable vendor monitoring binaries safely if previously chmod 000'd
for bin in /usr/bin/emdlogger1 /usr/sbin/HostsUpdater; do
    [ -e "$bin" ] && chmod 755 "$bin" 2>/dev/null || true
done

rm -rf "$TMPDIR"
sync
echo "[+] Configuration restored from $ARCHIVE."
echo "[!] Review /etc/config and run 'reboot' when ready to apply kernel/network state."
