#!/bin/sh
# ==============================================================================
# Device-Adapted Universal 5G CPE Unlock & Gateway Script
# Target Hardware: Airtel Zyxel NR7002 / AOD4101ZYR / MitraStar F4101 ODU
# SoC: MediaTek MT6890 / T750 (ARM64) | Modem: Quectel RG500L-ARS (CCCI)
# Verified against live OpenWrt 21.02.7 / Linux 5.4.238-svn29805
# ==============================================================================

# Load persistent carrier-neutral settings if present (never hardcode Airtel-only values)
[ -f /etc/universal_cpe.conf ] && . /etc/universal_cpe.conf

APN_OVERRIDE="${APN_OVERRIDE:-}"
APPLY_BAND_MASK="${APPLY_BAND_MASK:-0}"
APPLY_RAT_MODE="${APPLY_RAT_MODE:-}"
USE_USIM="${USE_USIM:-auto}"
ENABLE_ADB_LAN="${ENABLE_ADB_LAN:-0}"
DISABLE_SCD_REBOOT="${DISABLE_SCD_REBOOT:-1}"
START_WATCHDOG="${START_WATCHDOG:-1}"

LOCK_FILE="/var/run/universal_cpe_unlock.lock"
if [ -f "$LOCK_FILE" ]; then
    OLD_PID=$(cat "$LOCK_FILE" 2>/dev/null)
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        echo "[!] Another universal_cpe_unlock.sh instance (PID $OLD_PID) is running; exiting."
        exit 0
    fi
fi
echo $$ > "$LOCK_FILE"
trap '' HUP
trap 'rm -f "$LOCK_FILE"' EXIT INT TERM

log_step() {
    echo "[+] $1"
    logger -t universal_cpe "$1" 2>/dev/null || true
}

add_ipt_rule_once() {
    local bin="$1" tbl="$2" chain="$3"
    shift 3
    if [ "$tbl" = "filter" ]; then
        "$bin" -C "$chain" "$@" 2>/dev/null || "$bin" -I "$chain" 1 "$@"
    else
        "$bin" -t "$tbl" -C "$chain" "$@" 2>/dev/null || "$bin" -t "$tbl" -I "$chain" 1 "$@"
    fi
}

find_active_ccmni() {
    for i in $(seq 0 20); do
        if ip addr show dev "ccmni${i}" scope global 2>/dev/null | grep -q 'inet'; then
            echo "ccmni${i}"
            return 0
        fi
    done
    return 1
}

log_step "Step 1: Neutralizing carrier locks, loggers & artificial switch QoS caps..."
# IMPORTANT: /usr/sbin/cm and /usr/bin/ztr69 are monitored by /usr/bin/hachi (reboots if missing).
# Keep them executable; bypass mtkSetPLMNLock via sequential MIPC/AT in Step 3 and TR-069 via sinkhole/7547 DROP.
for bin in /usr/bin/emdlogger1 /usr/sbin/HostsUpdater; do
    if [ -e "$bin" ] && [ -x "$bin" ]; then
        chmod 000 "$bin" || echo "[!] Warning: could not chmod 000 $bin"
    fi
done

for agent in /usr/script/greMonitorAgent.sh /usr/script/greTryToDoAgent.sh /usr/bin/SET_APLockingData.sh; do
    if [ -e "$agent" ]; then
        printf '#!/bin/sh\nexit 0\n' > "$agent"
        chmod 755 "$agent"
    fi
done
rm -f /app/AP_LOCKING /tmp/sysinfo/apLocking_list 2>/dev/null || true

# Disable AN8855 switch hardware L2 ACLs and artificial per-port CIR rate limits only if enabled (avoid unnecessary Port 0 link reset)
if command -v switch >/dev/null 2>&1; then
    if switch an8855 acl get en 2>/dev/null | grep -qi 'Enable'; then
        switch an8855 acl set en 0 >/dev/null 2>&1 || echo "[!] Warning: switch an8855 acl set en 0 failed"
    fi
    for p in 0 1 2 3 4; do
        RL_ST=$(switch an8855 qos get rateLimitEnable "$p" 2>/dev/null)
        if echo "$RL_ST" | grep -qi 'Ingress rate Enable'; then
            switch an8855 qos set rateLimitEnable "$p" 1 0 >/dev/null 2>&1 || true
        fi
        if echo "$RL_ST" | grep -qi 'Egress rate Enable'; then
            switch an8855 qos set rateLimitEnable "$p" 0 0 >/dev/null 2>&1 || true
        fi
        RL_VAL=$(switch an8855 qos get rateLimit "$p" 2>/dev/null)
        if echo "$RL_VAL" | grep -qE 'CIR [1-9][0-9]*'; then
            switch an8855 qos set rateLimit "$p" 0 0 0 0 >/dev/null 2>&1 || true
        fi
    done
fi
iptables -F GRE_FORWARD 2>/dev/null || true
ip6tables -F GRE_FORWARD 2>/dev/null || true
iptables -D FORWARD -j GRE_FORWARD 2>/dev/null || true
ip6tables -D FORWARD -j GRE_FORWARD 2>/dev/null || true

# Maintain complete idempotent downstream-router + 464XLAT rules inside /etc/firewall.user so fw3 reload preserves them
touch /etc/firewall.user 2>/dev/null || true
if [ -f /etc/firewall.user ]; then
    sed -i '/# BEGIN ODU_CUSTOM_FW/,/# END ODU_CUSTOM_FW/d' /etc/firewall.user
    cat << 'EOF' >> /etc/firewall.user
# BEGIN ODU_CUSTOM_FW
iptables -F GRE_FORWARD 2>/dev/null || true
ip6tables -F GRE_FORWARD 2>/dev/null || true
iptables -D FORWARD -j GRE_FORWARD 2>/dev/null || true
ip6tables -D FORWARD -j GRE_FORWARD 2>/dev/null || true
iptables -C INPUT -i br0 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -i br0 -j ACCEPT
iptables -C FORWARD -i br0 -o 464-clatd -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i br0 -o 464-clatd -j ACCEPT
iptables -C FORWARD -i 464-clatd -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i 464-clatd -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
iptables -C FORWARD -i br0 -o ccmni+ -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i br0 -o ccmni+ -j ACCEPT
iptables -C FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
iptables -t nat -C POSTROUTING -o 464-clatd -j MASQUERADE 2>/dev/null || iptables -t nat -I POSTROUTING 1 -o 464-clatd -j MASQUERADE
iptables -t nat -C POSTROUTING -o ccmni+ -j MASQUERADE 2>/dev/null || iptables -t nat -I POSTROUTING 1 -o ccmni+ -j MASQUERADE
iptables -t mangle -C FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320 2>/dev/null || iptables -t mangle -I FORWARD 1 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320
iptables -t mangle -C POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320 2>/dev/null || iptables -t mangle -I POSTROUTING 1 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320
ip6tables -C INPUT -i br0 -j ACCEPT 2>/dev/null || ip6tables -I INPUT 1 -i br0 -j ACCEPT
ip6tables -C FORWARD -i br0 -o ccmni+ -j ACCEPT 2>/dev/null || ip6tables -I FORWARD 1 -i br0 -o ccmni+ -j ACCEPT
ip6tables -C FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || ip6tables -I FORWARD 1 -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
ip6tables -C FORWARD -i 464-clatd -o ccmni+ -j ACCEPT 2>/dev/null || ip6tables -I FORWARD 1 -i 464-clatd -o ccmni+ -j ACCEPT
ip6tables -C FORWARD -i ccmni+ -o 464-clatd -j ACCEPT 2>/dev/null || ip6tables -I FORWARD 1 -i ccmni+ -o 464-clatd -j ACCEPT
ip6tables -t mangle -C FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || ip6tables -t mangle -I FORWARD 1 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
# END ODU_CUSTOM_FW
EOF
fi

if [ -x /etc/init.d/mdlogger ]; then
    /etc/init.d/mdlogger disable 2>/dev/null || true
    /etc/init.d/mdlogger stop 2>/dev/null || true
fi

if [ "$DISABLE_SCD_REBOOT" = "1" ] && command -v uci >/dev/null 2>&1; then
    if uci get scd.features >/dev/null 2>&1; then
        uci set scd.features.modem_reboot_ap='0'
        uci commit scd
    fi
fi

for cronf in /etc/crontabs/root /etc/crontabs/admin /var/spool/cron/crontabs/admin; do
    if [ -f "$cronf" ]; then
        sed -i '/luci-main-web/d;/cmdsh/d' "$cronf"
    fi
done
killall -9 cmdsh 2>/dev/null || true

for p in $(ps | grep -E 'emdlogger1|HostsUpdater|greMonitor|greTry' | grep -v grep | awk '{print $1}'); do
    kill -9 "$p" 2>/dev/null || true
done

log_step "Step 2: Preserving UART console & ensuring LAN-only SSH / LuCI shadow persistence..."
[ -f /etc/releaseVersion ] && mv /etc/releaseVersion /etc/releaseVersion.disabled 2>/dev/null || true
[ ! -c /dev/ttyS0 ] && mknod -m 600 /dev/ttyS0 c 4 64 2>/dev/null || true
[ ! -c /dev/console ] && mknod -m 600 /dev/console c 5 1 2>/dev/null || true

if [ -x /usr/sbin/dropbear ] && [ -f /etc/mycert/ssh.rsa ]; then
    if ! pidof dropbear >/dev/null 2>&1; then
        /usr/sbin/dropbear -r /etc/mycert/ssh.rsa -p 22 -P /var/run/dropbear.pid
    fi
fi

# Sync admin password hash from /etc/passwd into /etc/shadow & ensure rpcd allows admin login
if [ -f /etc/passwd ] && [ -f /etc/shadow ]; then
    ADMIN_HASH=$(awk -F: '$1=="admin"{print $2}' /etc/passwd)
    SHADOW_HASH=$(awk -F: '$1=="admin"{print $2}' /etc/shadow)
    if [ -n "$ADMIN_HASH" ] && [ "$ADMIN_HASH" != "$SHADOW_HASH" ]; then
        sed -i '/^admin:/d' /etc/shadow
        printf 'admin:%s:18724:0:99999:7:::\n' "$ADMIN_HASH" >> /etc/shadow
        chmod 600 /etc/shadow
        [ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart </dev/null >/dev/null 2>&1 || true
    fi
fi
if command -v uci >/dev/null 2>&1 && uci -q get rpcd.@rpcd[0] >/dev/null 2>&1; then
    if ! uci show rpcd 2>/dev/null | grep -q "username='admin'"; then
        uci add rpcd login >/dev/null 2>&1
        uci set rpcd.@login[-1].username='admin'
        uci set rpcd.@login[-1].password='$p$admin'
        uci add_list rpcd.@login[-1].read='*'
        uci add_list rpcd.@login[-1].write='*'
        uci commit rpcd 2>/dev/null || true
        [ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart </dev/null >/dev/null 2>&1 || true
    fi
fi

if command -v uci >/dev/null 2>&1 && [ "$ENABLE_ADB_LAN" = "1" ]; then
    uci set usb.adb.service_adb_enable='1' 2>/dev/null || true
    uci set usb.adb.service_adb_tcp_port='5555' 2>/dev/null || true
    uci set usb.config.mipcboot='0' 2>/dev/null || true
    uci commit usb 2>/dev/null || true
    [ -x /etc/init.d/adb-tcp ] && /etc/init.d/adb-tcp restart 2>/dev/null || true
fi

log_step "Step 3: Sequential SIM selection, PLMN-lock recovery & cellular data setup..."
EXTRA_V6_DNS=""
if command -v mipc_wan_cli >/dev/null 2>&1; then
    CUR_SIM_MAP=$(mipc_wan_cli --at_cmd 'AT+ESIMMAP?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+ESIMMAP: *\([0-9]*\).*/\1/p' | head -n 1)
    if [ "$USE_USIM" = "1" ] && [ "$CUR_SIM_MAP" != "1" ]; then
        log_step "Selecting Physical USIM slot (AT+ESIMMAP=1)..."
        mipc_wan_cli --at_cmd='AT+ESIMMAP=1' >/dev/null 2>&1 || echo "[!] Warning: AT+ESIMMAP=1 failed"
        sleep 2
    elif [ "$USE_USIM" = "0" ] && [ "$CUR_SIM_MAP" != "2" ]; then
        log_step "Selecting Embedded eSIM slot (AT+ESIMMAP=2)..."
        mipc_wan_cli --at_cmd='AT+ESIMMAP=2' >/dev/null 2>&1 || echo "[!] Warning: AT+ESIMMAP=2 failed"
        sleep 2
    elif [ "$USE_USIM" = "auto" ] && [ "$CUR_SIM_MAP" != "1" ]; then
        # Probe physical USIM only if embedded SIM failed or explicitly requested; otherwise test current map first
        CPIN_ST=$(mipc_wan_cli --at_cmd 'AT+CPIN?' 2>/dev/null | tr -d '\r')
        if ! echo "$CPIN_ST" | grep -q 'READY'; then
            mipc_wan_cli --at_cmd='AT+ESIMMAP=1' >/dev/null 2>&1 || true
            sleep 2
        fi
    fi

    if [ -n "$APPLY_RAT_MODE" ]; then
        mipc_wan_cli --nw_set_rat "$APPLY_RAT_MODE" >/dev/null 2>&1 || echo "[!] Warning: nw_set_rat failed"
    fi
    if [ "$APPLY_BAND_MASK" = "1" ]; then
        mipc_wan_cli --at_cmd='AT+EPBSEH="00000082","00000091","0000000500000080","000000050000008000002000"' >/dev/null 2>&1 || echo "[!] Warning: AT+EPBSEH failed"
    fi

    # Detect carrier APN dynamically by SIM PLMN (returns e.g. Jionet for Jio) unless overridden
    APN_JSON=$(mipc_wan_cli --apn_provision_by_sim 2>/dev/null | tr -d '\r')
    PROV_APN=$(echo "$APN_JSON" | sed -n 's/.*"apn"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    SIM_PLMN=$(echo "$APN_JSON" | sed -n 's/.*"plmn"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    TARGET_APN="${APN_OVERRIDE:-$PROV_APN}"

    ACT_WAN=$(find_active_ccmni || true)
    CFUN_VAL=$(mipc_wan_cli --at_cmd 'AT+CFUN?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+CFUN: *\([0-9]*\).*/\1/p' | head -n 1)
    CEREG_STAT=$(mipc_wan_cli --at_cmd 'AT+CEREG?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+CEREG: *[0-9]*,\([0-9]*\).*/\1/p' | head -n 1)
    C5GREG_STAT=$(mipc_wan_cli --at_cmd 'AT+C5GREG?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+C5GREG: *[0-9]*,\([0-9]*\).*/\1/p' | head -n 1)
    EOPS_RAW=$(mipc_wan_cli --at_cmd 'AT+EOPS?' 2>/dev/null | tr -d '\r' | head -n 2)

    NEED_REG=0
    [ "$CFUN_VAL" != "1" ] && NEED_REG=1
    [ -z "$ACT_WAN" ] && NEED_REG=1
    if [ "$CEREG_STAT" != "1" ] && [ "$CEREG_STAT" != "5" ] && [ "$C5GREG_STAT" != "1" ] && [ "$C5GREG_STAT" != "5" ]; then
        NEED_REG=1
    fi

    if [ "$NEED_REG" = "1" ] && [ -n "$TARGET_APN" ]; then
        log_step "Configuring SIM PLMN=${SIM_PLMN:-unknown} APN=${TARGET_APN} (CFUN=${CFUN_VAL:-?}, WAN=${ACT_WAN:-none})..."
        IA_CUR=$(mipc_wan_cli --apn_ia_get 2>/dev/null | tr -d '\r')
        if ! echo "$IA_CUR" | grep -qi "IA apn:${TARGET_APN}"; then
            mipc_wan_cli --check_ia "$TARGET_APN" 19 3 3 "" "" 0 0xfffdffff >/dev/null 2>&1 || true
            mipc_wan_cli --apn_ia_set "$TARGET_APN" 3 3 0 >/dev/null 2>&1 || true
        fi
        mipc_wan_cli --at_cmd "AT+CGDCONT=1,\"IPV4V6\",\"$TARGET_APN\"" >/dev/null 2>&1 || true

        # Always re-check CFUN? after check_ia / cm PLMN lock and force radio ON if needed
        CFUN_VAL=$(mipc_wan_cli --at_cmd 'AT+CFUN?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+CFUN: *\([0-9]*\).*/\1/p' | head -n 1)
        if [ "$CFUN_VAL" != "1" ]; then
            mipc_wan_cli --nw_radio_state_set 1 >/dev/null 2>&1 || true
            mipc_wan_cli --at_cmd 'AT+CFUN=1' >/dev/null 2>&1 || true
            sleep 2
        fi
        if [ -n "$SIM_PLMN" ] && ! echo "$EOPS_RAW" | grep -q "\"$SIM_PLMN\""; then
            mipc_wan_cli --at_cmd 'AT+EOPS=0' >/dev/null 2>&1 || true
        elif [ "$CEREG_STAT" != "1" ] && [ "$CEREG_STAT" != "5" ] && [ "$C5GREG_STAT" != "1" ] && [ "$C5GREG_STAT" != "5" ]; then
            mipc_wan_cli --at_cmd 'AT+EOPS=0' >/dev/null 2>&1 || true
        fi

        # Wait sequentially for network registration + PS attach (up to 30s)
        for _ in $(seq 1 15); do
            CEREG_STAT=$(mipc_wan_cli --at_cmd 'AT+CEREG?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+CEREG: *[0-9]*,\([0-9]*\).*/\1/p' | head -n 1)
            C5GREG_STAT=$(mipc_wan_cli --at_cmd 'AT+C5GREG?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+C5GREG: *[0-9]*,\([0-9]*\).*/\1/p' | head -n 1)
            CGATT_STAT=$(mipc_wan_cli --at_cmd 'AT+CGATT?' 2>/dev/null | tr -d '\r' | sed -n 's/.*+CGATT: *\([0-9]*\).*/\1/p' | head -n 1)
            if [ "$CGATT_STAT" = "1" ] && { [ "$CEREG_STAT" = "1" ] || [ "$CEREG_STAT" = "5" ] || [ "$C5GREG_STAT" = "1" ] || [ "$C5GREG_STAT" = "5" ]; }; then
                log_step "Modem registered & attached (CEREG=${CEREG_STAT:-0}, C5GREG=${C5GREG_STAT:-0}, CGATT=1)."
                break
            fi
            sleep 2
        done

        # Activate data call with retries if no ccmni* has an IP yet
        ACT_WAN=$(find_active_ccmni || true)
        if [ -z "$ACT_WAN" ]; then
            for try in 1 2 3; do
                DC_RES=$(mipc_wan_cli --data_call_act "{\"apn\":\"$TARGET_APN\",\"ip_type\":3,\"roaming_type\":3,\"auth_type\":0,\"username\":\"\",\"password\":\"\",\"bearer_bitmask\":\"0xfffdffff\",\"mtu\":1500,\"mode\":1}" 2>/dev/null | tr -d '\r')
                log_step "data_call_act try=${try}: $DC_RES"
                if echo "$DC_RES" | grep -q '"result"[[:space:]]*:[[:space:]]*0'; then
                    V4_ADDR=$(echo "$DC_RES" | sed -n 's/.*"v4_addr"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
                    V4_GW=$(echo "$DC_RES" | sed -n 's/.*"v4_gw"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
                    DC_IF=$(echo "$DC_RES" | sed -n 's/.*"ifname"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
                    EXTRA_V6_DNS=$(echo "$DC_RES" | sed -n 's/.*"v6_dns1"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
                    if [ -n "$V4_ADDR" ] && [ -n "$DC_IF" ] && [ -n "$V4_GW" ]; then
                        ip route replace default via "$V4_GW" dev "$DC_IF" src "$V4_ADDR" 2>/dev/null || ip route replace default dev "$DC_IF" 2>/dev/null || true
                    fi
                    sleep 2
                    break
                fi
                sleep 3
            done
        fi
    fi
    # Ensure IMS (SMSoIP / VoLTE) is enabled so SMS gateway works across reboots
    if mipc_wan_cli --ims_get_config 2>/dev/null | grep -qi 'Current: Off'; then
        mipc_wan_cli --ims_set_config 1 >/dev/null 2>&1 || true
    fi
fi

log_step "Step 4: Idempotent firewall, LAN-only management, TR-069 block, NAT & TCP MSS clamping..."
if command -v ebtables >/dev/null 2>&1; then
    ebtables -F 2>/dev/null || true
    ebtables -t broute -F 2>/dev/null || true
    ebtables -t nat -F 2>/dev/null || true
fi
iptables -F GRE_FORWARD 2>/dev/null || true
ip6tables -F GRE_FORWARD 2>/dev/null || true
iptables -D FORWARD -j GRE_FORWARD 2>/dev/null || true
ip6tables -D FORWARD -j GRE_FORWARD 2>/dev/null || true

for port in 22 23 80 443 5555 7547 8443 17171 17172; do
    add_ipt_rule_once iptables filter INPUT -i ccmni+ -p tcp --dport "$port" -j DROP
    add_ipt_rule_once iptables filter INPUT -i 464-clatd -p tcp --dport "$port" -j DROP
    add_ipt_rule_once ip6tables filter INPUT -i ccmni+ -p tcp --dport "$port" -j DROP
done
for atport in 17171 17172; do
    add_ipt_rule_once iptables filter INPUT -i br0 -p tcp --dport "$atport" -j DROP
    add_ipt_rule_once ip6tables filter INPUT -i br0 -p tcp --dport "$atport" -j DROP
done
add_ipt_rule_once iptables nat acl_chain -i br0 -p tcp --dport 8443 -j ACCEPT
add_ipt_rule_once iptables filter OUTPUT -p tcp --dport 7547 -j DROP
add_ipt_rule_once ip6tables filter OUTPUT -p tcp --dport 7547 -j DROP

add_ipt_rule_once iptables filter INPUT -i br0 -j ACCEPT
add_ipt_rule_once iptables filter INPUT -i lo -j ACCEPT
add_ipt_rule_once iptables filter INPUT -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
add_ipt_rule_once iptables filter OUTPUT -j ACCEPT

add_ipt_rule_once ip6tables filter INPUT -i br0 -j ACCEPT
add_ipt_rule_once ip6tables filter INPUT -i lo -j ACCEPT
add_ipt_rule_once ip6tables filter INPUT -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
add_ipt_rule_once ip6tables filter OUTPUT -j ACCEPT

iptables -D FORWARD -i br0 -o ccmni+ -j ACCEPT 2>/dev/null || true
iptables -D FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
add_ipt_rule_once iptables filter FORWARD -i br0 -o 464-clatd -j ACCEPT
add_ipt_rule_once iptables filter FORWARD -i 464-clatd -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
add_ipt_rule_once iptables filter FORWARD -i br0 -o ccmni+ -j ACCEPT
add_ipt_rule_once iptables filter FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

add_ipt_rule_once iptables nat POSTROUTING -o 464-clatd -j MASQUERADE
add_ipt_rule_once iptables nat POSTROUTING -o ccmni+ -j MASQUERADE

iptables -t mangle -D FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1340 2>/dev/null || true
iptables -t mangle -D POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1340 2>/dev/null || true
add_ipt_rule_once iptables mangle FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320
add_ipt_rule_once iptables mangle POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1320

ip6tables -D FORWARD -i br0 -o ccmni+ -j ACCEPT 2>/dev/null || true
ip6tables -D FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
add_ipt_rule_once ip6tables filter FORWARD -i br0 -o ccmni+ -j ACCEPT
add_ipt_rule_once ip6tables filter FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
add_ipt_rule_once ip6tables filter FORWARD -i 464-clatd -o ccmni+ -j ACCEPT
add_ipt_rule_once ip6tables filter FORWARD -i ccmni+ -o 464-clatd -j ACCEPT
add_ipt_rule_once ip6tables mangle FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu

echo 1 > /proc/sys/net/ipv4/ip_forward
echo 1 > /proc/sys/net/ipv6/conf/all/forwarding
for _rpf in /proc/sys/net/ipv4/conf/*/rp_filter; do
    [ -w "$_rpf" ] && echo 0 > "$_rpf" 2>/dev/null || true
done

log_step "Step 5: Configuring DNS/DHCP & non-disruptive ACS sinkholing..."
HOSTS_FILE="/tmp/dnsmasq_localhost.conf"
touch "$HOSTS_FILE"
for dom in testacs.airtelbroadband.in verne.corteca.airtelbroadband.in gre.fwabng.airtelbroadband.in; do
    if ! grep -q "[[:space:]]${dom}$" "$HOSTS_FILE"; then
        printf "127.0.0.1 %s\n::1 %s\n" "$dom" "$dom" >> "$HOSTS_FILE"
    fi
done

if command -v uci >/dev/null 2>&1 && uci get dhcp.@dnsmasq[0] >/dev/null 2>&1; then
    uci set dhcp.@dnsmasq[0].localservice='0' 2>/dev/null || true
    for dom in testacs.airtelbroadband.in verne.corteca.airtelbroadband.in gre.fwabng.airtelbroadband.in; do
        if ! uci get dhcp.@dnsmasq[0].address 2>/dev/null | grep -q "$dom"; then
            uci add_list dhcp.@dnsmasq[0].address="/${dom}/127.0.0.1" 2>/dev/null || true
            uci add_list dhcp.@dnsmasq[0].address="/${dom}/::1" 2>/dev/null || true
        fi
    done
    if [ -f /etc/IPP_file/udhcpd.conf ] && uci -q get dhcp.lan >/dev/null 2>&1; then
        # Avoid competing DHCPv4 server in dnsmasq when vendor udhcpd serves br0 (keep IPv6 odhcpd active)
        uci set dhcp.lan.ignore='1' 2>/dev/null || true
    fi
    uci commit dhcp 2>/dev/null || true
fi

# Unconditionally harden /etc/dnsmasq.conf even when UCI dhcp exists (vendor ccc_be launches dnsmasq --conf-file=/etc/dnsmasq.conf)
DNS_CHANGED=0
if [ -f /etc/dnsmasq.conf ]; then
    if [ -n "$ACT_WAN" ] && grep -qE '^server=.*@ccmni[0-9]+$' /etc/dnsmasq.conf 2>/dev/null; then
        if grep -E '^server=.*@ccmni[0-9]+$' /etc/dnsmasq.conf | grep -qv "@${ACT_WAN}$"; then
            sed -i '/^server=.*@ccmni[0-9]\+$/d' /etc/dnsmasq.conf
            DNS_CHANGED=1
        fi
    fi
    if grep -q '^cache-size=0$' /etc/dnsmasq.conf 2>/dev/null; then
        sed -i 's/^cache-size=0$/cache-size=150/' /etc/dnsmasq.conf
        DNS_CHANGED=1
    fi
    for opt in "no-resolv" "no-dhcp-interface=br0"; do
        if ! grep -q "^${opt}$" /etc/dnsmasq.conf 2>/dev/null; then
            echo "$opt" >> /etc/dnsmasq.conf
            DNS_CHANGED=1
        fi
    done
    for srv in "1.1.1.1" "8.8.8.8" "2606:4700:4700::1111" "2405:200:800::11" "$EXTRA_V6_DNS"; do
        [ -z "$srv" ] && continue
        if ! grep -q "^server=${srv}$" /etc/dnsmasq.conf; then
            echo "server=${srv}" >> /etc/dnsmasq.conf
            DNS_CHANGED=1
        fi
    done
fi
if [ "$DNS_CHANGED" = "1" ] || ! pidof dnsmasq >/dev/null 2>&1 || ps | grep -v grep | grep -q 'dnsmasq --interface=br0'; then
    killall -9 dnsmasq 2>/dev/null || true
    sleep 1
    if [ -f /etc/dnsmasq.conf ]; then
        dnsmasq --conf-file=/etc/dnsmasq.conf 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null || true
    else
        /etc/init.d/dnsmasq restart 2>/dev/null || true
    fi
elif command -v uci >/dev/null 2>&1 && uci get dhcp.@dnsmasq[0] >/dev/null 2>&1; then
    /etc/init.d/dnsmasq reload 2>/dev/null || killall -HUP dnsmasq 2>/dev/null || true
else
    killall -HUP dnsmasq 2>/dev/null || true
fi

DHCP_CHANGED=0
for conf in /etc/IPP_file/udhcpd.conf /etc/udhcpd.conf; do
    if [ -f "$conf" ]; then
        if ! grep -q '^opt dns 192\.168\.0\.1$' "$conf" || ! grep -q '^end 192\.168\.0\.249$' "$conf" || ! grep -q '^option lease 43200$' "$conf" || ! grep -q '^opt domain lan$' "$conf"; then
            sed -i 's/^opt router .*/opt router 192.168.0.1/' "$conf"
            sed -i 's/^opt dns .*/opt dns 192.168.0.1/' "$conf"
            sed -i 's/^opt domain.*/opt domain lan/' "$conf"
            sed -i 's/^start .*/start 192.168.0.100/' "$conf"
            sed -i 's/^end .*/end 192.168.0.249/' "$conf"
            sed -i 's/^max_leases .*/max_leases 150/' "$conf"
            sed -i 's/^option lease .*/option lease 43200/' "$conf"
            DHCP_CHANGED=1
        fi
    fi
done
if [ -f /etc/IPP_file/udhcpd.conf ] && { [ "$DHCP_CHANGED" = "1" ] || ! pidof udhcpd >/dev/null 2>&1; }; then
    killall udhcpd 2>/dev/null || true
    sleep 1
    /usr/sbin/udhcpd /etc/IPP_file/udhcpd.conf </dev/null >/dev/null 2>&1 &
fi

if [ -x /usr/bin/web_ports_setup.sh ]; then
    /usr/bin/web_ports_setup.sh 2>/dev/null || true
fi

log_step "Step 6: Aligning 464XLAT (CLAT) / native IPv4 routing & MTU..."
if [ -x /usr/bin/clat_hotplug.sh ]; then
    /usr/bin/clat_hotplug.sh 2>/dev/null || true
fi

if [ -x /usr/bin/update_cellular_status.sh ]; then
    /usr/bin/update_cellular_status.sh >/dev/null 2>&1 || true
fi

if [ "$START_WATCHDOG" = "1" ] && [ -x /usr/bin/odu_watchdog.sh ]; then
    if ! ps | grep -v grep | grep -q 'odu_watchdog.sh'; then
        if [ -x /etc/init.d/universal-cpe ]; then
            /etc/init.d/universal-cpe start >/dev/null 2>&1 || true
        else
            /usr/bin/odu_watchdog.sh </dev/null >/dev/null 2>&1 &
        fi
    fi
fi

if [ -x /usr/bin/set_led.sh ]; then
    /usr/bin/set_led.sh green 2>/dev/null || true
fi

touch /tmp/.odu_unlocked
log_step "Device-adapted Universal CPE configuration completed."
