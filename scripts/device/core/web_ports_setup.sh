#!/bin/sh
# ==============================================================================
# Web Server Port Split Enforcer for Airtel Zyxel NR7002 / AOD4101ZYR
#   - Port 80 & 443 (HTTP/HTTPS): OpenWrt LuCI via uhttpd (when installed)
#   - Port 8443 (HTTPS): Airtel Original WebUI via mini_httpd2 (/etc/mini_httpd2.conf)
#   - Port 8080 (loopback): mini_httpd1 moved off port 80 so /usr/bin/hachi stays satisfied
# Safe on stock firmware without uhttpd: leaves mini_httpd on 80/443 untouched.
# ==============================================================================

if [ ! -x /usr/sbin/uhttpd ] || ! command -v uci >/dev/null 2>&1 || ! uci -q get uhttpd.main >/dev/null 2>&1; then
    # Stock firmware without uhttpd: ensure mini_httpd remains on 80/443 if previously shifted
    if [ -f /etc/mini_httpd1.conf ] && grep -q '^port=8080$' /etc/mini_httpd1.conf; then
        sed -i 's/^port=8080$/port=80/; /^host=127\.0\.0\.1$/d' /etc/mini_httpd1.conf
        [ -f /tmp/mini_httpd1.pid ] && kill "$(cat /tmp/mini_httpd1.pid 2>/dev/null)" 2>/dev/null || true
        sleep 1
        /usr/bin/mini_httpd -C /etc/mini_httpd1.conf </dev/null >/dev/null 2>&1 || true
    fi
    if [ -f /etc/mini_httpd2.conf ] && grep -q '^port=8443$' /etc/mini_httpd2.conf; then
        sed -i 's/^port=8443$/port=443/' /etc/mini_httpd2.conf
        [ -f /tmp/mini_httpd2.pid ] && kill "$(cat /tmp/mini_httpd2.pid 2>/dev/null)" 2>/dev/null || true
        sleep 1
        /usr/bin/mini_httpd -C /etc/mini_httpd2.conf </dev/null >/dev/null 2>&1 || true
    fi
    exit 0
fi

# 1. Move mini_httpd1 off port 80 -> 127.0.0.1:8080
if [ -f /etc/mini_httpd1.conf ]; then
    NEED_MINI1=0
    if grep -q '^port=80$' /etc/mini_httpd1.conf; then
        sed -i 's/^port=80$/port=8080/' /etc/mini_httpd1.conf
        NEED_MINI1=1
    fi
    if ! grep -q '^host=127\.0\.0\.1$' /etc/mini_httpd1.conf; then
        echo 'host=127.0.0.1' >> /etc/mini_httpd1.conf
        NEED_MINI1=1
    fi
    if [ "$NEED_MINI1" = "1" ] || netstat -tulnp 2>/dev/null | grep -E ':80[[:space:]]' | grep -q mini_httpd; then
        if [ -f /tmp/mini_httpd1.pid ]; then
            kill "$(cat /tmp/mini_httpd1.pid 2>/dev/null)" 2>/dev/null || true
            sleep 1
        fi
        /usr/bin/mini_httpd -C /etc/mini_httpd1.conf >/dev/null 2>&1 || true
    fi
fi

# 2. Move mini_httpd2 off port 443 -> 8443 so HSTS-cached browsers open LuCI on 443 while Airtel UI stays live on :8443
if [ -f /etc/mini_httpd2.conf ]; then
    NEED_MINI2=0
    if grep -q '^port=443$' /etc/mini_httpd2.conf; then
        sed -i 's/^port=443$/port=8443/' /etc/mini_httpd2.conf
        NEED_MINI2=1
    fi
    if [ "$NEED_MINI2" = "1" ] || netstat -tulnp 2>/dev/null | grep -E ':443[[:space:]]' | grep -q mini_httpd; then
        if [ -f /tmp/mini_httpd2.pid ]; then
            kill "$(cat /tmp/mini_httpd2.pid 2>/dev/null)" 2>/dev/null || true
            sleep 1
        fi
        /usr/bin/mini_httpd -C /etc/mini_httpd2.conf >/dev/null 2>&1 || true
    fi
fi

# 3. Ensure uhttpd serves LuCI on HTTP:80 AND HTTPS:443 (with EC SAN cert when missing)
if [ ! -s /etc/uhttpd.crt ] || [ ! -s /etc/uhttpd.key ]; then
    if command -v openssl >/dev/null 2>&1; then
        openssl req -x509 -nodes -days 1825 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
            -keyout /etc/uhttpd.key -out /etc/uhttpd.crt \
            -subj "/CN=192.168.0.1/O=OpenWrt/C=IN" \
            -addext "subjectAltName=IP:192.168.0.1,DNS:OpenWrt.lan" >/dev/null 2>&1 || true
        chmod 600 /etc/uhttpd.key 2>/dev/null || true
    fi
fi

uci delete uhttpd.main.listen_http 2>/dev/null || true
uci add_list uhttpd.main.listen_http='0.0.0.0:80'
uci add_list uhttpd.main.listen_http='[::]:80'
uci delete uhttpd.main.listen_https 2>/dev/null || true
uci add_list uhttpd.main.listen_https='0.0.0.0:443'
uci add_list uhttpd.main.listen_https='[::]:443'
uci set uhttpd.main.redirect_https='0'
uci set uhttpd.main.home='/www'
uci set uhttpd.main.ubus_prefix='/ubus'
uci set uhttpd.main.cert='/etc/uhttpd.crt'
uci set uhttpd.main.key='/etc/uhttpd.key'
uci commit uhttpd 2>/dev/null || true

# Ensure LuCI has a valid Bootstrap theme configured in UCI so dispatcher.lua never throws "No valid theme found"
if [ -d /www/luci-static/bootstrap ]; then
    [ -e /etc/uci-defaults/30_luci-theme-bootstrap ] && /bin/sh /etc/uci-defaults/30_luci-theme-bootstrap >/dev/null 2>&1 && rm -f /etc/uci-defaults/30_luci-theme-bootstrap || true
    if ! uci -q get luci.themes.Bootstrap >/dev/null 2>&1; then
        uci -q get luci.themes >/dev/null 2>&1 || uci set luci.themes='internal'
        uci set luci.themes.Bootstrap='/luci-static/bootstrap'
    fi
    CUR_MEDIA=$(uci -q get luci.main.mediaurlbase 2>/dev/null || true)
    if [ -z "$CUR_MEDIA" ] || [ ! -d "/www${CUR_MEDIA}" ]; then
        uci set luci.main.mediaurlbase='/luci-static/bootstrap'
    fi
    uci commit luci 2>/dev/null || true
fi

if [ -x /etc/init.d/uhttpd ]; then
    /etc/init.d/uhttpd enable 2>/dev/null || true
    if ! netstat -tulnp 2>/dev/null | grep -E ':80[[:space:]]' | grep -q uhttpd || \
       ! netstat -tulnp 2>/dev/null | grep -E ':443[[:space:]]' | grep -q uhttpd; then
        /etc/init.d/uhttpd restart 2>/dev/null || /etc/init.d/uhttpd start 2>/dev/null || true
    fi
fi
