#!/bin/sh
# ==============================================================================
# Carrier-Neutral 464XLAT (CLAT) Hotplug & Route Alignment Helper
# Target: Airtel Zyxel NR7002 / AOD4101ZYR (OpenWrt 21.02.7 / 19.07)
#
# Key adaptations vs upstream clat_hotplug.sh:
#   1. Dynamically scans ccmni0..ccmni20 for global IPv6 (no hardcoded interface)
#   2. Falls back to /sbin/464xlatcfg directly when netifd clatd UCI is absent
#   3. Replaces stale 464-clatd tunnel if cellular /64 prefix or ccmni* changes
#   4. Adds 192.0.0.1/32 onto 464-clatd so default route src 192.0.0.1 succeeds
#   5. Enforces prelocal IPv6 routing, MTU=1400, NAT, and idempotent TCP MSS=1340
# ==============================================================================

logger -t clat_hotplug "Interface event for: ${INTERFACE:-manual} action: ${ACTION:-align}"

if command -v switch >/dev/null 2>&1; then
    if switch an8855 acl get en 2>/dev/null | grep -qi 'Enable'; then
        switch an8855 acl set en 0 >/dev/null 2>&1 || true
    fi
fi
iptables -F GRE_FORWARD >/dev/null 2>&1 || true
ip6tables -F GRE_FORWARD >/dev/null 2>&1 || true
iptables -D FORWARD -j GRE_FORWARD >/dev/null 2>&1 || true
ip6tables -D FORWARD -j GRE_FORWARD >/dev/null 2>&1 || true

echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
echo 1 > /proc/sys/net/ipv6/conf/all/forwarding 2>/dev/null || true

# Detect active cellular interface with any global IPv6 address (exclude fe80:: link-local)
ACT_IF=""
ACT_V6=""
for i in $(seq 0 20); do
    d="ccmni${i}"
    v6=$(ip -6 addr show dev "$d" scope global 2>/dev/null | awk '/inet6 /{print $2}' | cut -d/ -f1 | head -n 1)
    if [ -n "$v6" ]; then
        ACT_IF="$d"
        ACT_V6="$v6"
        echo 2 > "/proc/sys/net/ipv6/conf/${ACT_IF}/accept_ra" 2>/dev/null || true
        break
    fi
done

HAS_NATIVE_V4=0
if ip route show default 2>/dev/null | grep -q 'dev ccmni'; then
    HAS_NATIVE_V4=1
fi

if [ -n "$ACT_IF" ] && [ "$HAS_NATIVE_V4" = "0" ]; then
    NEED_CLAT_CREATE=0
    if ! ip link show dev 464-clatd >/dev/null 2>&1; then
        NEED_CLAT_CREATE=1
    elif [ -r /proc/net/nat46/control ]; then
        CUR_CLAT_V6=$(grep -o 'local.v6 [^/]*' /proc/net/nat46/control 2>/dev/null | awk '{print $2}' | head -n 1)
        ACT_PFX=$(echo "$ACT_V6" | cut -d: -f1-4)
        CUR_PFX=$(echo "$CUR_CLAT_V6" | cut -d: -f1-4)
        if [ -z "$CUR_CLAT_V6" ] || [ "$ACT_PFX" != "$CUR_PFX" ]; then
            logger -t clat_hotplug "Recreating stale 464-clatd ($CUR_PFX -> $ACT_PFX on $ACT_IF)"
            /sbin/464xlatcfg 464-clatd >/dev/null 2>&1 || true
            NEED_CLAT_CREATE=1
        fi
    fi

    if [ "$NEED_CLAT_CREATE" = "1" ]; then
        if ubus list network.interface.clatd >/dev/null 2>&1; then
            ifup clatd >/dev/null 2>&1 || true
            sleep 2
        fi
        if ! ip link show dev 464-clatd >/dev/null 2>&1 && [ -x /sbin/464xlatcfg ]; then
            /sbin/464xlatcfg 464-clatd "$ACT_IF" 64:ff9b::/96 192.0.0.1 >/dev/null 2>&1 &
            sleep 2
        fi
    fi
fi

sync_lan_v6() {
    [ -z "$ACT_V6" ] && return 0
    ACT_PFX=$(echo "$ACT_V6" | cut -d: -f1-4)
    [ -z "$ACT_PFX" ] && return 0

    for old_v6 in $(ip -6 addr show dev br0 scope global 2>/dev/null | awk '/inet6 /{print $2}'); do
        case "$old_v6" in
            "${ACT_PFX}:"*) ;;
            *) ip -6 addr del "$old_v6" dev br0 >/dev/null 2>&1 || true ;;
        esac
    done
    for old_rt in $(ip -6 route show dev br0 2>/dev/null | awk '/::\/64/{print $1}' | grep -v '^fe80:'); do
        if [ "$old_rt" != "${ACT_PFX}::/64" ]; then
            ip -6 route del "$old_rt" dev br0 >/dev/null 2>&1 || true
        fi
    done
    ip -6 route replace "${ACT_PFX}::/64" dev br0 metric 50 >/dev/null 2>&1 || logger -t clat_hotplug "WARN: failed br0 route ${ACT_PFX}::/64"

    if [ -d /etc/IPP_file ] && [ ! -L /etc/IPP_file/radvd.conf ]; then
        ln -sf /etc/radvd.conf /etc/IPP_file/radvd.conf 2>/dev/null || true
    fi

    if [ -f /etc/radvd.conf ] || [ -x /usr/sbin/radvd ]; then
        if ! grep -q "prefix ${ACT_PFX}::/64" /etc/radvd.conf 2>/dev/null || \
           grep -q "AdvValidLifetime 0;" /etc/radvd.conf 2>/dev/null || \
           ! grep -q "AdvPreferredLifetime 300;" /etc/radvd.conf 2>/dev/null; then
            NOW_TS=$(date +%s 2>/dev/null || echo 0)
            DEP_FILE="/tmp/.radvd_dep_pfx"
            TMP_DEP="/tmp/.radvd_dep_pfx.tmp"
            : > "$TMP_DEP"
            if [ -f "$DEP_FILE" ]; then
                while read -r dp dts; do
                    [ -z "$dp" ] && continue
                    [ "$dp" = "$ACT_PFX" ] && continue
                    AGE=$((NOW_TS - ${dts:-0}))
                    if [ "$AGE" -ge 0 ] && [ "$AGE" -lt 320 ]; then
                        echo "$dp $dts" >> "$TMP_DEP"
                    fi
                done < "$DEP_FILE"
            fi
            for cur_p in $(awk '/^[[:space:]]*prefix[[:space:]]/{print $2}' /etc/radvd.conf 2>/dev/null | cut -d/ -f1 | cut -d: -f1-4); do
                [ -z "$cur_p" ] && continue
                echo "$cur_p" | grep -qE '^(:|fe80)' && continue
                [ "$cur_p" = "$ACT_PFX" ] && continue
                if ! grep -q "^${cur_p} " "$TMP_DEP" 2>/dev/null; then
                    echo "$cur_p $NOW_TS" >> "$TMP_DEP"
                fi
            done
            # Record current ACT_PFX too so future changes/ccc_be overwrites never lose it
            echo "$ACT_PFX $NOW_TS" >> "$TMP_DEP"
            mv "$TMP_DEP" "$DEP_FILE"

            BR0_LL=$(ip -6 addr show dev br0 scope link 2>/dev/null | awk '/inet6 /{print $2}' | cut -d/ -f1 | head -n 1)
            BR0_LL="${BR0_LL:-fe80::1}"
            cat << EOF > /etc/radvd.conf
interface br0
{
	AdvSendAdvert on;
	AdvManagedFlag off;
	AdvOtherConfigFlag on;
	MinRtrAdvInterval 3;
	MaxRtrAdvInterval 15;
	AdvIntervalOpt on;
	AdvCurHopLimit 64;
	AdvReachableTime 0;
	AdvLinkMTU 1400;
	AdvDefaultLifetime 60;
	AdvDefaultPreference medium;
	AdvRetransTimer 0;
	prefix ${ACT_PFX}::/64
	{
		AdvOnLink on;
		AdvAutonomous on;
		AdvRouterAddr off;
		AdvValidLifetime 600;
		AdvPreferredLifetime 300;
		DecrementLifetimes off;
	};
EOF
            while read -r dp dts; do
                [ -z "$dp" ] && continue
                [ "$dp" = "$ACT_PFX" ] && continue
                cat << EOF >> /etc/radvd.conf
	prefix ${dp}::/64
	{
		AdvOnLink on;
		AdvAutonomous on;
		AdvRouterAddr off;
		AdvValidLifetime 120;
		AdvPreferredLifetime 0;
		DecrementLifetimes off;
	};
EOF
            done < "$DEP_FILE"
            cat << EOF >> /etc/radvd.conf
	RDNSS ${BR0_LL}
	{
		AdvRDNSSLifetime 30;
	};
};
EOF
            if pidof radvd >/dev/null 2>&1; then
                killall -HUP radvd 2>/dev/null || true
            elif [ -x /usr/sbin/radvd ]; then
                /usr/sbin/radvd -C /etc/IPP_file/radvd.conf -mlogfile -l /var/log/radvd.log -d1 >/dev/null 2>&1 &
            fi
        fi
    fi
}

# Align nat46 prelocal routing, 192.0.0.1/32 local address, default IPv4 route & NAT
if [ -r /proc/net/nat46/control ]; then
    CLAT_IP6=$(grep -o 'local.v6 [^/]*' /proc/net/nat46/control 2>/dev/null | awk '{print $2}' | head -n 1)
    if [ -n "$CLAT_IP6" ] && ip link show dev 464-clatd >/dev/null 2>&1; then
        ip link set dev 464-clatd mtu 1360 >/dev/null 2>&1 || true
        ip link set dev 464-clatd up >/dev/null 2>&1 || true
        ip addr replace 192.0.0.1/32 dev 464-clatd 2>/dev/null || true

        ip -6 rule del pref 0 >/dev/null 2>&1 || true
        ip -6 rule del pref 1 >/dev/null 2>&1 || true
        ip -6 rule add from all lookup local pref 1 >/dev/null 2>&1 || true
        ip -6 rule add to "$CLAT_IP6" lookup prelocal pref 0 >/dev/null 2>&1 || true
        ip -6 route replace "$CLAT_IP6" dev 464-clatd table prelocal 2>/dev/null || logger -t clat_hotplug "ERROR: failed prelocal route for $CLAT_IP6"

        if [ "$HAS_NATIVE_V4" = "0" ]; then
            ip route replace default dev 464-clatd src 192.0.0.1 metric 2048 2>/dev/null || logger -t clat_hotplug "ERROR: failed default v4 route via 464-clatd"
        fi

        if [ -n "$ACT_IF" ]; then
            ip -6 rule del pref 4200000001 >/dev/null 2>&1 || true
            ip -6 rule del iif 464-clatd failed_policy >/dev/null 2>&1 || true
            ip -6 rule del iif "$ACT_IF" failed_policy >/dev/null 2>&1 || true
        fi

        sync_lan_v6

        iptables -C FORWARD -i br0 -o 464-clatd -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i br0 -o 464-clatd -j ACCEPT
        iptables -C FORWARD -i 464-clatd -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i 464-clatd -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
        iptables -t nat -C POSTROUTING -o 464-clatd -j MASQUERADE 2>/dev/null || iptables -t nat -I POSTROUTING 1 -o 464-clatd -j MASQUERADE
        ip6tables -C FORWARD -i 464-clatd -o ccmni+ -j ACCEPT 2>/dev/null || ip6tables -I FORWARD 1 -i 464-clatd -o ccmni+ -j ACCEPT
        ip6tables -C FORWARD -i ccmni+ -o 464-clatd -j ACCEPT 2>/dev/null || ip6tables -I FORWARD 1 -i ccmni+ -o 464-clatd -j ACCEPT

        logger -t clat_hotplug "464XLAT aligned on ${ACT_IF:-unknown} with CLAT_IP6=$CLAT_IP6 (MTU 1360, br0 ${ACT_PFX:-?}::/64)"
    fi
fi

# Always ensure native IPv4 + IPv6 LAN<->WAN forwarding, NAT & radvd sync (even when nat46 module exists alongside native IPv4)
if [ -n "$ACT_V6" ]; then
    sync_lan_v6
fi
iptables -C FORWARD -i br0 -o ccmni+ -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i br0 -o ccmni+ -j ACCEPT
iptables -C FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
iptables -t nat -C POSTROUTING -o ccmni+ -j MASQUERADE 2>/dev/null || iptables -t nat -I POSTROUTING 1 -o ccmni+ -j MASQUERADE
ip6tables -C FORWARD -i br0 -o ccmni+ -j ACCEPT 2>/dev/null || ip6tables -I FORWARD 1 -i br0 -o ccmni+ -j ACCEPT
ip6tables -C FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || ip6tables -I FORWARD 1 -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

# Always ensure TCP MSS clamping (fits 1360-byte 464XLAT IPv4 / 1380-byte Jio IPv6 PMTU)
iptables -t mangle -D FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1340 2>/dev/null || true
iptables -t mangle -D POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1340 2>/dev/null || true
iptables -t mangle -C FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320 2>/dev/null || iptables -t mangle -I FORWARD 1 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320
iptables -t mangle -C POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320 2>/dev/null || iptables -t mangle -I POSTROUTING 1 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320
ip6tables -t mangle -C FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || ip6tables -t mangle -I FORWARD 1 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
