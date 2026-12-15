#!/bin/sh
# ==============================================================================
# Fast Carrier-Neutral Cellular Data & 464XLAT Reconnect Helper
# Invoked by LuCI Cell Lock / Band Manager after AT+CFUN=4 -> AT+CFUN=1
# Target: Airtel Zyxel NR7002 / AOD4101ZYR (MediaTek MT6890 / RG500L-ARS)
# ==============================================================================

[ -f /etc/universal_cpe.conf ] && . /etc/universal_cpe.conf
APN_OVERRIDE="${APN_OVERRIDE:-}"

LOCK_FILE="/var/run/modem_reconnect.lock"
if [ -f "$LOCK_FILE" ]; then
    OLD_PID=$(cat "$LOCK_FILE" 2>/dev/null)
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        echo "BUSY: modem_reconnect.sh already running (PID $OLD_PID)"
        exit 0
    fi
fi
echo $$ > "$LOCK_FILE"
trap 'rm -f "$LOCK_FILE"' EXIT INT TERM

find_active_ccmni() {
    for i in $(seq 0 20); do
        if ip addr show dev "ccmni${i}" scope global 2>/dev/null | grep -q 'inet'; then
            echo "ccmni${i}"
            return 0
        fi
    done
    return 1
}

# Ensure radio is ON (CFUN=1)
CFUN_VAL=$(mipc_wan_cli --at_cmd 'AT+CFUN?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+CFUN: *\([0-9]*\).*/\1/p' | head -n 1)
if [ "$CFUN_VAL" != "1" ]; then
    mipc_wan_cli --nw_radio_state_set 1 >/dev/null 2>&1 || true
    mipc_wan_cli --at_cmd 'AT+CFUN=1' >/dev/null 2>&1 || true
    sleep 2
fi

# Wait sequentially for network registration + PS attach (up to 24s)
REG_OK=0
C5=""
C4=""
ATT=""
for _ in $(seq 1 12); do
    C5=$(mipc_wan_cli --at_cmd 'AT+C5GREG?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+C5GREG: *[0-9]*,\([0-9]*\).*/\1/p' | head -n 1)
    C4=$(mipc_wan_cli --at_cmd 'AT+CEREG?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+CEREG: *[0-9]*,\([0-9]*\).*/\1/p' | head -n 1)
    ATT=$(mipc_wan_cli --at_cmd 'AT+CGATT?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+CGATT: *\([0-9]*\).*/\1/p' | head -n 1)
    if [ "$ATT" = "1" ] && { [ "$C5" = "1" ] || [ "$C5" = "5" ] || [ "$C4" = "1" ] || [ "$C4" = "5" ]; }; then
        REG_OK=1
        break
    fi
    sleep 2
done

if [ "$REG_OK" != "1" ]; then
    echo "NO_REG: C5GREG=${C5:-?} CEREG=${C4:-?} CGATT=${ATT:-?}"
    logger -t modem_reconnect "Registration failed/timed out (C5=$C5 C4=$C4 ATT=$ATT)" 2>/dev/null || true
    exit 1
fi

ACT_WAN=$(find_active_ccmni || true)
if [ -z "$ACT_WAN" ]; then
    APN_JSON=$(mipc_wan_cli --apn_provision_by_sim 2>/dev/null | tr -d '\r')
    PROV_APN=$(echo "$APN_JSON" | sed -n 's/.*"apn"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    TARGET_APN="${APN_OVERRIDE:-$PROV_APN}"
    if [ -n "$TARGET_APN" ]; then
        IA_CUR=$(mipc_wan_cli --apn_ia_get 2>/dev/null | tr -d '\r')
        if ! echo "$IA_CUR" | grep -qi "IA apn:${TARGET_APN}"; then
            mipc_wan_cli --check_ia "$TARGET_APN" 19 3 3 "" "" 0 0xfffdffff >/dev/null 2>&1 || true
            mipc_wan_cli --apn_ia_set "$TARGET_APN" 3 3 0 >/dev/null 2>&1 || true
        fi
        CGD_CUR=$(mipc_wan_cli --at_cmd 'AT+CGDCONT?' 2>/dev/null | tr -d '\r')
        if ! echo "$CGD_CUR" | grep -qi "\"$TARGET_APN\""; then
            mipc_wan_cli --at_cmd "AT+CGDCONT=1,\"IPV4V6\",\"$TARGET_APN\"" >/dev/null 2>&1 || true
        fi

        for try in 1 2 3; do
            DC_RES=$(mipc_wan_cli --data_call_act "{\"apn\":\"$TARGET_APN\",\"ip_type\":3,\"roaming_type\":3,\"auth_type\":0,\"username\":\"\",\"password\":\"\",\"bearer_bitmask\":\"0xfffdffff\",\"mtu\":1500,\"mode\":1}" 2>/dev/null | tr -d '\r')
            if echo "$DC_RES" | grep -q '"result"[[:space:]]*:[[:space:]]*0'; then
                V4_ADDR=$(echo "$DC_RES" | sed -n 's/.*"v4_addr"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
                V4_GW=$(echo "$DC_RES" | sed -n 's/.*"v4_gw"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
                V6_GW=$(echo "$DC_RES" | sed -n 's/.*"v6_gw"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
                DC_IF=$(echo "$DC_RES" | sed -n 's/.*"ifname"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
                if [ -n "$DC_IF" ]; then
                    echo 2 > "/proc/sys/net/ipv6/conf/${DC_IF}/accept_ra" 2>/dev/null || true
                    if [ -n "$V6_GW" ] && ! ip -6 route show default 2>/dev/null | grep -q "dev ${DC_IF}"; then
                        ip -6 route replace default via "$V6_GW" dev "$DC_IF" metric 100 2>/dev/null || true
                    fi
                fi
                if [ -n "$V4_ADDR" ] && [ -n "$DC_IF" ] && [ -n "$V4_GW" ]; then
                    ip route replace default via "$V4_GW" dev "$DC_IF" src "$V4_ADDR" 2>/dev/null || ip route replace default dev "$DC_IF" 2>/dev/null || true
                fi
                sleep 1
                break
            fi
            sleep 2
        done
    fi
fi

ACT_WAN=$(find_active_ccmni || true)
if [ -z "$ACT_WAN" ]; then
    echo "NO_PDN: failed to acquire ccmni IP (APN=${TARGET_APN:-unknown})"
    logger -t modem_reconnect "Data call failed after registration (APN=${TARGET_APN:-unknown})" 2>/dev/null || true
    exit 2
fi

# Ensure dnsmasq upstream DNS & cache survive immediate cm/ccc_be interface reload
if [ -f /etc/dnsmasq.conf ]; then
    NEED_DNS=0
    grep -q '^cache-size=0$' /etc/dnsmasq.conf 2>/dev/null && { sed -i 's/^cache-size=0$/cache-size=150/' /etc/dnsmasq.conf; NEED_DNS=1; }
    for opt in "no-resolv" "no-dhcp-interface=br0"; do
        grep -q "^${opt}$" /etc/dnsmasq.conf 2>/dev/null || { echo "$opt" >> /etc/dnsmasq.conf; NEED_DNS=1; }
    done
    for srv in "1.1.1.1" "8.8.8.8" "2606:4700:4700::1111" "2405:200:800::11"; do
        grep -q "^server=${srv}$" /etc/dnsmasq.conf 2>/dev/null || { echo "server=${srv}" >> /etc/dnsmasq.conf; NEED_DNS=1; }
    done
    if [ "$NEED_DNS" = "1" ] || ! pidof dnsmasq >/dev/null 2>&1; then
        killall -9 dnsmasq 2>/dev/null || true
        sleep 1
        dnsmasq --conf-file=/etc/dnsmasq.conf >/dev/null 2>&1 || true
    fi
fi

[ -x /usr/bin/clat_hotplug.sh ] && /usr/bin/clat_hotplug.sh >/dev/null 2>&1 || true
[ -x /usr/bin/update_cellular_status.sh ] && /usr/bin/update_cellular_status.sh >/dev/null 2>&1 || true

echo "RECONNECTED: IF=${ACT_WAN} C5=${C5:-0} C4=${C4:-0}"
logger -t modem_reconnect "Reconnected on ${ACT_WAN} (C5=${C5:-0} C4=${C4:-0})" 2>/dev/null || true
exit 0
