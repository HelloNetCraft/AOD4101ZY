#!/bin/sh
# ==============================================================================
# Read-Only Post-Deployment Verification Script (Phase 8 / Section 9)
# Runs strictly sequential AT checks (never mipc_test --help, never parallel AT)
# ==============================================================================

echo "=== 1. SYSTEM & KERNEL ==="
uname -a
cat /etc/openwrt_release 2>/dev/null || true
uptime

echo "=== 2. HARDWARE & SWITCH ==="
uname -m
ls /dev/ttyCMIPC* 2>/dev/null | head -n 5
command -v switch >/dev/null 2>&1 && switch an8855 acl get en 2>/dev/null || echo "switch utility absent"
swconfig dev switch0 show 2>/dev/null | tail -n 15 || true

echo "=== 3. SERVICES, PERSISTENCE & WATCHDOG ==="
ls -la /etc/rc.d/*universal-cpe* /etc/init.d/universal-cpe /etc/releaseVersion* 2>/dev/null || true
ps | grep -E 'mini_httpd|uhttpd|rpcd|dnsmasq|udhcpd|dropbear|odu_watchdog|ztr69|emdlogger1|HostsUpdater|/usr/sbin/cm' | grep -v grep
echo "Watchdog count: $(ps | grep 'odu_watchdog.sh' | grep -v grep | wc -l)"
[ -f /var/run/odu_watchdog.pid ] && echo "Watchdog PID: $(cat /var/run/odu_watchdog.pid)"

echo "=== 4. NETWORK INTERFACES, ROUTES & 464XLAT ==="
ip addr show | grep -E '^[0-9]+:|inet'
ip route show default
ip -6 rule show
ip -6 route show table prelocal 2>/dev/null || true

echo "=== 5. FIREWALL, GRE_FORWARD & MSS CLAMPING ==="
echo "GRE_FORWARD v4 rules: $(iptables -S GRE_FORWARD 2>/dev/null | wc -l)"
echo "GRE_FORWARD v6 rules: $(ip6tables -S GRE_FORWARD 2>/dev/null | wc -l)"
echo "INPUT v4 rules: $(iptables -S INPUT 2>/dev/null | wc -l)"
iptables -t nat -S POSTROUTING 2>/dev/null | head -n 10
iptables -t mangle -S FORWARD 2>/dev/null | grep -i tcpmss || true
iptables -t mangle -S POSTROUTING 2>/dev/null | grep -i tcpmss || true

echo "=== 6. CELLULAR STATUS JSON & SEQUENTIAL AT ==="
cat /tmp/cellular_status.json 2>/dev/null || echo "No /tmp/cellular_status.json"
if command -v mipc_wan_cli >/dev/null 2>&1; then
    for cmd in "AT+CGMM" "AT+CGMR" "AT+COPS?" "AT+ERAT?" "AT+C5GREG?" "AT+CEREG?" "AT+EPBSEH?" "AT+EMMCHLCK?" "AT+CESQ" "AT+CSQ" "AT+EDMFAPP=6,3" "AT+EDMFAPP=6,10" "AT+CGDCONT?"; do
        echo "--- $cmd ---"
        mipc_wan_cli --at_cmd="$cmd" 2>&1 | tr -d '\r'
    done
fi

echo "=== 7. DNS & CONNECTIVITY TESTS ==="
nslookup google.com 127.0.0.1 2>&1 | head -n 10 || true
nslookup testacs.airtelbroadband.in 127.0.0.1 2>&1 | head -n 10 || true
wget -T 5 -q -O - http://detectportal.firefox.com/success.txt 2>&1; echo " (wget rc=$?)"
ping -c 3 -W 2 1.1.1.1 2>&1 || true
ping -c 3 -W 2 -s 1372 1.1.1.1 2>&1 || true
ping -6 -c 3 -W 2 2606:4700:4700::1111 2>&1 || true
