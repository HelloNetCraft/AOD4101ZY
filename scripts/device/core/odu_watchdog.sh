#!/bin/sh
# ==============================================================================
# Safe Non-Looping ODU Health & Boot-Settle Watchdog (procd-compatible)
# Target: Airtel Zyxel NR7002 / AOD4101ZYR (OpenWrt 21.02.7 / 19.07)
# ==============================================================================

PID_FILE="/var/run/odu_watchdog.pid"
if [ -f "$PID_FILE" ]; then
    OLD_PID=$(cat "$PID_FILE" 2>/dev/null)
    if [ -n "$OLD_PID" ] && [ "$OLD_PID" != "$$" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        exit 0
    fi
fi
echo $$ > "$PID_FILE"
trap 'rm -f "$PID_FILE"' EXIT INT TERM

# If started at boot (--boot or before /tmp/.odu_unlocked exists), wait until vendor S99zz_rc4mstcinit
# (ccc_be, cm, dnsmasq, mini_httpd2) and cm's initial mtkSetPLMNLock pass finish (~25-40s), so cm/ccc_be
# do not overwrite CFUN=1 or dnsmasq right after universal_cpe_unlock.sh runs.
BOOT_FAST_TICKS=0
if [ "$1" = "--boot" ] || [ ! -f /tmp/.odu_unlocked ]; then
    BOOT_FAST_TICKS=8
    logger -t odu_watchdog "Boot settle: waiting for ccc_be, cm, dnsmasq & mtkSetPLMNLock..."
    SETTLE_TICKS=0
    for idx in $(seq 1 25); do
        if pidof ccc_be >/dev/null 2>&1 && pidof cm >/dev/null 2>&1 && pidof dnsmasq >/dev/null 2>&1; then
            SETTLE_TICKS=$((SETTLE_TICKS + 1))
            if [ "$SETTLE_TICKS" -ge 5 ] || logread 2>/dev/null | grep -q 'mtkSetPLMNLock'; then
                sleep 4
                break
            fi
        fi
        sleep 2
    done
    if [ -x /usr/bin/universal_cpe_unlock.sh ]; then
        START_WATCHDOG=0 /usr/bin/universal_cpe_unlock.sh >/dev/null 2>&1 || true
    fi
fi

FAIL_COUNT=0
LAST_FIX_TS=0
TICK=0

while true; do
    if [ "$BOOT_FAST_TICKS" -gt 0 ]; then
        sleep 10
        BOOT_FAST_TICKS=$((BOOT_FAST_TICKS - 1))
    else
        sleep 30
    fi
    TICK=$((TICK + 1))

    # Keep switch hardware ACL and port rate limiters disabled ONLY when vendor re-enables them
    # (Calling qos set rateLimitEnable unconditionally flaps Port 0 Ethernet)
    if command -v switch >/dev/null 2>&1; then
        if switch an8855 acl get en 2>/dev/null | grep -qi 'Enable'; then
            switch an8855 acl set en 0 >/dev/null 2>&1 || true
        fi
        for p in 0 1 2 3 4; do
            RL_ST=$(switch an8855 qos get rateLimitEnable "$p" 2>/dev/null)
            if echo "$RL_ST" | grep -qi 'Ingress rate Enable'; then
                switch an8855 qos set rateLimitEnable "$p" 1 0 >/dev/null 2>&1 || true
            fi
            if echo "$RL_ST" | grep -qi 'Egress rate Enable'; then
                switch an8855 qos set rateLimitEnable "$p" 0 0 >/dev/null 2>&1 || true
            fi
        done
    fi
    iptables -F GRE_FORWARD >/dev/null 2>&1 || true
    ip6tables -F GRE_FORWARD >/dev/null 2>&1 || true
    iptables -D FORWARD -j GRE_FORWARD >/dev/null 2>&1 || true
    ip6tables -D FORWARD -j GRE_FORWARD >/dev/null 2>&1 || true
    iptables -C FORWARD -i br0 -o ccmni+ -j ACCEPT >/dev/null 2>&1 || iptables -I FORWARD 1 -i br0 -o ccmni+ -j ACCEPT
    iptables -C FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT >/dev/null 2>&1 || iptables -I FORWARD 1 -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
    if ip link show dev 464-clatd >/dev/null 2>&1; then
        iptables -C FORWARD -i br0 -o 464-clatd -j ACCEPT >/dev/null 2>&1 || iptables -I FORWARD 1 -i br0 -o 464-clatd -j ACCEPT
        iptables -C FORWARD -i 464-clatd -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT >/dev/null 2>&1 || iptables -I FORWARD 1 -i 464-clatd -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
        iptables -t nat -C POSTROUTING -o 464-clatd -j MASQUERADE >/dev/null 2>&1 || iptables -t nat -I POSTROUTING 1 -o 464-clatd -j MASQUERADE
    fi
    ip6tables -C FORWARD -i br0 -o ccmni+ -j ACCEPT >/dev/null 2>&1 || ip6tables -I FORWARD 1 -i br0 -o ccmni+ -j ACCEPT
    ip6tables -C FORWARD -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT >/dev/null 2>&1 || ip6tables -I FORWARD 1 -i ccmni+ -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

    # Keep LuCI HTTP port 80 / HTTPS port 443 and Airtel 8443 split intact
    if [ -x /usr/bin/web_ports_setup.sh ]; then
        if ! netstat -tulnp 2>/dev/null | grep -E ':80[[:space:]]' | grep -q uhttpd || \
           ! netstat -tulnp 2>/dev/null | grep -E ':443[[:space:]]' | grep -q uhttpd; then
            /usr/bin/web_ports_setup.sh >/dev/null 2>&1 || true
        fi
    fi

    # Keep persistent LAN DHCPv4 pool (.100-.249, 12h lease, gateway/DNS 192.168.0.1, domain lan) if ccc_be rewrites udhcpd.conf
    NEED_DHCP_RESTART=0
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
                NEED_DHCP_RESTART=1
            fi
        fi
    done
    if [ -f /etc/IPP_file/udhcpd.conf ] && { [ "$NEED_DHCP_RESTART" = "1" ] || ! pidof udhcpd >/dev/null 2>&1; }; then
        killall udhcpd 2>/dev/null || true
        sleep 1
        /usr/sbin/udhcpd /etc/IPP_file/udhcpd.conf >/dev/null 2>&1 &
    fi

    # Keep ACS sinkholes (IPv4 + IPv6) & upstream DNS servers in /etc/dnsmasq.conf if ccc_be overwrites them
    if [ -f /tmp/dnsmasq_localhost.conf ] && ! grep -q '^::1 testacs\.airtelbroadband\.in$' /tmp/dnsmasq_localhost.conf 2>/dev/null; then
        printf "127.0.0.1 testacs.airtelbroadband.in\n::1 testacs.airtelbroadband.in\n127.0.0.1 verne.corteca.airtelbroadband.in\n::1 verne.corteca.airtelbroadband.in\n127.0.0.1 gre.fwabng.airtelbroadband.in\n::1 gre.fwabng.airtelbroadband.in\n" >> /tmp/dnsmasq_localhost.conf
        killall -HUP dnsmasq 2>/dev/null || true
    fi
    NEED_DNS_RESTART=0
    ACT_WAN=""
    for i in $(seq 0 20); do
        if ip addr show dev "ccmni${i}" scope global 2>/dev/null | grep -q 'inet'; then
            ACT_WAN="ccmni${i}"
            break
        fi
    done
    if [ -f /etc/dnsmasq.conf ]; then
        if [ -n "$ACT_WAN" ] && grep -qE '^server=.*@ccmni[0-9]+$' /etc/dnsmasq.conf 2>/dev/null; then
            if grep -E '^server=.*@ccmni[0-9]+$' /etc/dnsmasq.conf | grep -qv "@${ACT_WAN}$"; then
                sed -i '/^server=.*@ccmni[0-9]\+$/d' /etc/dnsmasq.conf
                NEED_DNS_RESTART=1
            fi
        fi
        if grep -q '^cache-size=0$' /etc/dnsmasq.conf 2>/dev/null; then
            sed -i 's/^cache-size=0$/cache-size=150/' /etc/dnsmasq.conf
            NEED_DNS_RESTART=1
        fi
        for opt in "no-resolv" "no-dhcp-interface=br0"; do
            if ! grep -q "^${opt}$" /etc/dnsmasq.conf 2>/dev/null; then
                echo "$opt" >> /etc/dnsmasq.conf
                NEED_DNS_RESTART=1
            fi
        done
        for srv in "1.1.1.1" "8.8.8.8" "2606:4700:4700::1111" "2405:200:800::11"; do
            if ! grep -q "^server=${srv}$" /etc/dnsmasq.conf 2>/dev/null; then
                echo "server=${srv}" >> /etc/dnsmasq.conf
                NEED_DNS_RESTART=1
            fi
        done
    fi
    if [ "$NEED_DNS_RESTART" = "1" ] || ! pidof dnsmasq >/dev/null 2>&1 || ps | grep -v grep | grep -q 'dnsmasq --interface=br0'; then
        killall -9 dnsmasq 2>/dev/null || true
        sleep 1
        dnsmasq --conf-file=/etc/dnsmasq.conf >/dev/null 2>&1 || true
    fi

    # Keep IPv6 LAN /64 return route on br0, radvd.conf & 464-clatd synced with active ccmni* prefix
    for i in $(seq 0 20); do
        v6pfx=$(ip -6 addr show dev "ccmni${i}" scope global 2>/dev/null | awk '/inet6 /{print $2}' | cut -d/ -f1 | cut -d: -f1-4 | head -n 1)
        if [ -n "$v6pfx" ]; then
            NEED_CLAT_ALIGN=0
            if ! ip -6 route show dev br0 2>/dev/null | grep -q "^${v6pfx}::/64 " || \
               ! grep -q "prefix ${v6pfx}::/64" /etc/radvd.conf 2>/dev/null || \
               grep -q "AdvValidLifetime 0;" /etc/radvd.conf 2>/dev/null || \
               ! grep -q "AdvPreferredLifetime 300;" /etc/radvd.conf 2>/dev/null; then
                NEED_CLAT_ALIGN=1
            fi
            if ! ip route show default 2>/dev/null | grep -q 'dev ccmni'; then
                clat_pfx=$(grep -o 'local.v6 [^/]*' /proc/net/nat46/control 2>/dev/null | awk '{print $2}' | cut -d: -f1-4 | head -n 1)
                if [ "$clat_pfx" != "$v6pfx" ] || ! ip route show default 2>/dev/null | grep -q 'dev 464-clatd'; then
                    NEED_CLAT_ALIGN=1
                fi
            fi
            if [ "$NEED_CLAT_ALIGN" = "1" ] && [ -x /usr/bin/clat_hotplug.sh ]; then
                /usr/bin/clat_hotplug.sh >/dev/null 2>&1 || true
            fi
            break
        fi
    done

    # Ensure LAN SSH daemon remains alive
    if [ -x /usr/sbin/dropbear ] && [ -f /etc/mycert/ssh.rsa ]; then
        if ! pidof dropbear >/dev/null 2>&1; then
            /usr/sbin/dropbear -r /etc/mycert/ssh.rsa -p 22 -P /var/run/dropbear.pid >/dev/null 2>&1 || true
        fi
    fi

    # Refresh /tmp/cellular_status.json every ~60s (2 ticks) sequentially
    if [ $((TICK % 2)) -eq 0 ] && [ -x /usr/bin/update_cellular_status.sh ]; then
        /usr/bin/update_cellular_status.sh >/dev/null 2>&1 || true
    fi

    # Check IPv4 / IPv6 connectivity (DNS + ICMP fallback)
    V4_OK=0
    V6_OK=0
    if ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 || nslookup cloudflare.com 1.1.1.1 >/dev/null 2>&1; then
        V4_OK=1
    fi
    if ping -6 -c 1 -W 2 2606:4700:4700::1111 >/dev/null 2>&1 || nslookup cloudflare.com 2606:4700:4700::1111 >/dev/null 2>&1; then
        V6_OK=1
    fi

    if [ "$V4_OK" = "1" ] || [ "$V6_OK" = "1" ]; then
        # Plug-and-play LuCI auto-provisioning: once real SIM WAN comes online, install missing LuCI/uhttpd/ubus packages
        LUCI_COMPLETE=0
        if [ -x /usr/sbin/uhttpd ] && [ -f /usr/lib/uhttpd_ubus.so ] && \
           [ -f /www/luci-static/bootstrap/cascade.css ] && \
           [ -f /www/luci-static/resources/view/status/include/10_system.js ] && \
           [ -f /www/luci-static/resources/view/network/interfaces.js ]; then
            LUCI_COMPLETE=1
        fi
        if [ "$LUCI_COMPLETE" = "0" ] && [ ! -f /tmp/.uhttpd_autoprov_done ] && command -v opkg >/dev/null 2>&1; then
            AP_CNT=$(cat /tmp/.uhttpd_autoprov_cnt 2>/dev/null || echo 0)
            if [ "$AP_CNT" -lt 3 ] && nslookup downloads.openwrt.org >/dev/null 2>&1; then
                echo $((AP_CNT + 1)) > /tmp/.uhttpd_autoprov_cnt
                logger -t odu_watchdog "WAN online with incomplete LuCI; auto-installing uhttpd/theme/modules (attempt $((AP_CNT + 1)))"
                if [ -f /etc/opkg.conf ]; then
                    grep -q '^arch all ' /etc/opkg.conf 2>/dev/null || echo 'arch all 1' >> /etc/opkg.conf
                    grep -q '^arch noarch ' /etc/opkg.conf 2>/dev/null || echo 'arch noarch 1' >> /etc/opkg.conf
                    grep -q 'arch aarch64_generic' /etc/opkg.conf 2>/dev/null || echo 'arch aarch64_generic 15' >> /etc/opkg.conf
                fi
                if [ -f /etc/opkg/distfeeds.conf ] && ! grep -q 'downloads\.openwrt\.org' /etc/opkg/distfeeds.conf 2>/dev/null; then
                    cat << 'FEEDEOF' >> /etc/opkg/distfeeds.conf
src/gz openwrt_base https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/base
src/gz openwrt_luci https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/luci
src/gz openwrt_packages https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/packages
FEEDEOF
                fi
                opkg update >/dev/null 2>&1 || true
                mkdir -p /tmp/.odu_wd_ipks
                for pkg in libubus20210630 uhttpd uhttpd-mod-ubus uhttpd-mod-lua cgi-io rpcd-mod-file rpcd-mod-iwinfo rpcd-mod-luci rpcd-mod-rrdns luci-theme-bootstrap luci-mod-status luci-mod-network luci-mod-system luci-mod-admin-full luci-proto-ipv6 luci-app-firewall sqlite3-cli lua luci-lib-nixio luasocket libubus-lua; do
                    if opkg install "$pkg" >/dev/null 2>&1 || opkg install --nodeps --force-overwrite "$pkg" >/dev/null 2>&1; then
                        continue
                    fi
                    # Fallback for vendor images whose /usr/lib/opkg/status lacks libc: download & extract data.tar.gz directly
                    ipk_rel=$(awk -v p="$pkg" '$0=="Package: "p{f=1} f&&/^Filename:/{print $2; exit}' /var/opkg-lists/openwrt_base /var/opkg-lists/openwrt_luci /var/opkg-lists/openwrt_packages 2>/dev/null | head -n 1)
                    if [ -n "$ipk_rel" ]; then
                        for feed in base luci packages; do
                            if wget -q -O /tmp/.odu_wd_ipks/p.ipk "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/${feed}/${ipk_rel}" 2>/dev/null || \
                               uclient-fetch -q -O /tmp/.odu_wd_ipks/p.ipk "https://downloads.openwrt.org/releases/21.02.7/packages/aarch64_generic/${feed}/${ipk_rel}" 2>/dev/null; then
                                tar -xzOf /tmp/.odu_wd_ipks/p.ipk ./data.tar.gz 2>/dev/null | tar -xzf - -C / 2>/dev/null || true
                                rm -f /tmp/.odu_wd_ipks/p.ipk
                                break
                            fi
                        done
                    fi
                done
                rm -rf /tmp/.odu_wd_ipks
                for d in /etc/uci-defaults/00_uhttpd_ubus /etc/uci-defaults/30_luci-* /etc/uci-defaults/50_luci-*; do
                    [ -e "$d" ] && /bin/sh "$d" >/dev/null 2>&1 && rm -f "$d" || true
                done
                if [ -x /usr/sbin/uhttpd ] && command -v uci >/dev/null 2>&1; then
                    if ! uci -q get uhttpd.main >/dev/null 2>&1; then
                        cat << 'UHEOF' > /etc/config/uhttpd
config uhttpd 'main'
	list listen_http '0.0.0.0:80'
	list listen_http '[::]:80'
	list listen_https '0.0.0.0:443'
	list listen_https '[::]:443'
	option redirect_https '0'
	option home '/www'
	option rfc1918_filter '1'
	option max_requests '3'
	option max_connections '100'
	option cert '/etc/uhttpd.crt'
	option key '/etc/uhttpd.key'
	option cgi_prefix '/cgi-bin'
	list lua_prefix '/cgi-bin/luci=/usr/lib/lua/luci/sgi/uhttpd.lua'
	option script_timeout '60'
	option network_timeout '30'
	option http_keepalive '20'
	option tcp_keepalive '1'
	option ubus_prefix '/ubus'
	option error_page '/cgi-bin/api'
UHEOF
                    fi
                    uci set uhttpd.main.error_page='/cgi-bin/api'
                    uci set uhttpd.main.rfc1918_filter='1'
                    uci commit uhttpd
                    [ -x /usr/bin/web_ports_setup.sh ] && /usr/bin/web_ports_setup.sh </dev/null >/dev/null 2>&1 || true
                    rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
                    [ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart </dev/null >/dev/null 2>&1 || true
                    [ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart </dev/null >/dev/null 2>&1 || true
                    [ -f /www/luci-static/bootstrap/cascade.css ] && [ -f /usr/lib/uhttpd_ubus.so ] && touch /tmp/.uhttpd_autoprov_done
                fi
            fi
        fi
    fi

    if [ "$V4_OK" = "1" ] && [ "$V6_OK" = "1" ]; then
        if [ "$FAIL_COUNT" -ne 0 ] && [ -x /usr/bin/set_led.sh ]; then
            /usr/bin/set_led.sh green >/dev/null 2>&1 || true
        fi
        FAIL_COUNT=0
        continue
    fi

    if [ "$V4_OK" = "1" ] || [ "$V6_OK" = "1" ]; then
        FAIL_COUNT=$((FAIL_COUNT + 1))
        [ -x /usr/bin/set_led.sh ] && /usr/bin/set_led.sh amber >/dev/null 2>&1 || true
    else
        FAIL_COUNT=$((FAIL_COUNT + 1))
        [ -x /usr/bin/set_led.sh ] && /usr/bin/set_led.sh blink-red >/dev/null 2>&1 || true
    fi

    NOW_TS=$(date +%s 2>/dev/null || echo 0)
    DIFF=$((NOW_TS - LAST_FIX_TS))

    HAS_CCMNI_IP=0
    for i in $(seq 0 20); do
        if ip addr show dev "ccmni${i}" scope global 2>/dev/null | grep -q 'inet'; then
            HAS_CCMNI_IP=1
            break
        fi
    done

    if { [ "$HAS_CCMNI_IP" = "0" ] && { [ "$BOOT_FAST_TICKS" -gt 0 ] || [ "$DIFF" -ge 30 ]; }; } || \
       { [ "$FAIL_COUNT" -ge 2 ] && [ "$DIFF" -ge 120 ]; }; then
        NEED_UNLOCK=0
        [ "$HAS_CCMNI_IP" = "0" ] && NEED_UNLOCK=1
        if [ "$V4_OK" = "0" ] && [ "$V6_OK" = "0" ] && grep -q '^USE_USIM=1$' /etc/universal_cpe.conf 2>/dev/null; then
            NEED_UNLOCK=1
        fi
        if [ "$NEED_UNLOCK" = "1" ] && [ -x /usr/bin/universal_cpe_unlock.sh ]; then
            logger -t odu_watchdog "Cellular link missing/offline (ccmni_ip=$HAS_CCMNI_IP v4=$V4_OK v6=$V6_OK count=$FAIL_COUNT); re-establishing SIM/PDN safely"
            START_WATCHDOG=0 /usr/bin/universal_cpe_unlock.sh </dev/null >/dev/null 2>&1 || true
        elif [ -x /usr/bin/clat_hotplug.sh ]; then
            logger -t odu_watchdog "Connectivity degraded (v4=$V4_OK v6=$V6_OK count=$FAIL_COUNT); re-aligning 464XLAT routes safely"
            /usr/bin/clat_hotplug.sh </dev/null >/dev/null 2>&1 || true
        fi
        LAST_FIX_TS="$NOW_TS"
        FAIL_COUNT=0
    fi
done
