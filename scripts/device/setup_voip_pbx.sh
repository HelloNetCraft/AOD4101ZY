#!/bin/sh
# Configure LAN-only Asterisk 18 PJSIP PBX for Zyxel NR7002 / AOD4101ZYR
set -e

AST_DIR="/etc/asterisk"
VOIP_META="/etc/odu_sms/voip_accounts.json"

mkdir -p "$AST_DIR" /etc/odu_sms /var/log/asterisk/cdr-csv /var/run/asterisk /var/lib/asterisk/astdb
chmod 700 /etc/odu_sms

gen_secret() {
    head -c 9 /dev/urandom | hexdump -v -e '1/1 "%02x"'
}

# Preserve existing secrets if already provisioned, otherwise generate per-device passwords
if [ -f "$VOIP_META" ] && grep -q '"1001"' "$VOIP_META"; then
    PW1001=$(jsonfilter -i "$VOIP_META" -e '@.extensions[0].password' 2>/dev/null || true)
    PW1002=$(jsonfilter -i "$VOIP_META" -e '@.extensions[1].password' 2>/dev/null || true)
    PW1003=$(jsonfilter -i "$VOIP_META" -e '@.extensions[2].password' 2>/dev/null || true)
fi
[ -z "$PW1001" ] && PW1001="odu$(gen_secret | cut -c1-12)"
[ -z "$PW1002" ] && PW1002="odu$(gen_secret | cut -c1-12)"
[ -z "$PW1003" ] && PW1003="odu$(gen_secret | cut -c1-12)"

cat > "$VOIP_META" <<EOF
{
  "server": "192.168.0.1",
  "sip_port": 5060,
  "transport": "UDP/TCP",
  "rtp_range": "10000-10100",
  "cellular_voice_supported": false,
  "cellular_voice_reason": "NR7002/AOD4101ZYR has no ALSA/PCM audio codec path (+CAVIMS: 0, no /dev/snd, unbound mt6880-afe-pcm)",
  "extensions": [
    {"ext": "1001", "label": "Main Phone", "password": "${PW1001}"},
    {"ext": "1002", "label": "Secondary Phone", "password": "${PW1002}"},
    {"ext": "1003", "label": "Computer Softphone", "password": "${PW1003}"}
  ]
}
EOF
chmod 0600 "$VOIP_META"

cat > "$AST_DIR/modules.conf" <<'EOF'
[modules]
autoload=yes
noload = chan_alsa.so
noload = chan_console.so
noload = chan_sip.so
noload = app_macro.so
noload = res_hep.so
noload = res_hep_pjsip.so
noload = res_hep_rtcp.so
noload = res_http_websocket.so
noload = res_pjsip_transport_websocket.so
noload = res_pjsip_outbound_publish.so
noload = res_pjsip_publish_asterisk.so
noload = res_pjsip_exten_state.so
noload = app_voicemail_imap.so
noload = app_voicemail_odbc.so
EOF

cat > "$AST_DIR/http.conf" <<'EOF'
[general]
enabled=no
EOF

cat > "$AST_DIR/manager.conf" <<'EOF'
[general]
enabled=no
EOF

cat > "$AST_DIR/rtp.conf" <<'EOF'
[general]
rtpstart=10000
rtpend=10100
strictrtp=yes
icesupport=no
EOF

cat > "$AST_DIR/cdr.conf" <<'EOF'
[general]
enable=yes
unanswered=yes
congestion=yes
safeshutdown=yes

[csv]
usegmtime=no
loguniqueid=yes
loguserfield=yes
EOF

cat > "$AST_DIR/acl.conf" <<'EOF'
[lan_acl]
deny=0.0.0.0/0
permit=192.168.0.0/16
permit=172.16.0.0/12
permit=10.0.0.0/8
permit=127.0.0.1/32
EOF

cat > "$AST_DIR/pjsip.conf" <<EOF
[global]
type=global
user_agent=Zyxel-ODU-PBX/1.0

[transport-udp]
type=transport
protocol=udp
bind=192.168.0.1:5060
local_net=192.168.0.0/16
local_net=172.16.0.0/12
local_net=10.0.0.0/8
local_net=127.0.0.0/8

[transport-tcp]
type=transport
protocol=tcp
bind=192.168.0.1:5060
local_net=192.168.0.0/16
local_net=172.16.0.0/12
local_net=10.0.0.0/8
local_net=127.0.0.0/8

[endpoint_lan](!)
type=endpoint
context=internal
disallow=all
allow=ulaw
allow=alaw
direct_media=no
rtp_symmetric=yes
force_rport=yes
rewrite_contact=yes
dtmf_mode=rfc4733
acl=lan_acl
timers=yes

[auth_user](!)
type=auth
auth_type=userpass

[aor_user](!)
type=aor
max_contacts=3
remove_existing=yes
qualify_frequency=30

; Extension 1001 - Main Phone
[1001](endpoint_lan)
auth=1001
aors=1001
callerid="Main Phone" <1001>

[1001](auth_user)
username=1001
password=${PW1001}

[1001](aor_user)

; Extension 1002 - Secondary Phone
[1002](endpoint_lan)
auth=1002
aors=1002
callerid="Secondary Phone" <1002>

[1002](auth_user)
username=1002
password=${PW1002}

[1002](aor_user)

; Extension 1003 - Computer Softphone
[1003](endpoint_lan)
auth=1003
aors=1003
callerid="Computer Softphone" <1003>

[1003](auth_user)
username=1003
password=${PW1003}

[1003](aor_user)
EOF

cat > "$AST_DIR/extensions.conf" <<'EOF'
[general]
static=yes
writeprotect=yes
autofallthrough=yes

[internal]
; Local VoIP extensions (1001, 1002, 1003)
exten => _100[1-3],1,NoOp(ODU Local VoIP Call: ${CALLERID(all)} -> ${EXTEN})
 same => n,Dial(PJSIP/${EXTEN},45,tT)
 same => n,Hangup()

; RTP Echo Test (dial 600 to verify real two-way audio)
exten => 600,1,NoOp(ODU RTP Echo Test from ${CALLERID(num)})
 same => n,Answer()
 same => n,Wait(0.2)
 same => n,Echo()
 same => n,Hangup()

; 1kHz Milliwatt Audio Test (dial 601 to verify downstream audio)
exten => 601,1,NoOp(ODU Milliwatt Audio Test from ${CALLERID(num)})
 same => n,Answer()
 same => n,Milliwatt(m)
 same => n,Hangup()

; External cellular PSTN numbers are not routed (hardware lacks audio codec / VoLTE path)
exten => _+X.,1,NoOp(Cellular PSTN blocked: no hardware audio path)
 same => n,Playtones(congestion)
 same => n,Wait(1.5)
 same => n,Congestion(2)
 same => n,Hangup()

exten => _0X.,1,Goto(+${EXTEN},1)
exten => _XXXXXXXXXX,1,Goto(+${EXTEN},1)
EOF

if id asterisk >/dev/null 2>&1; then
    chown -R 0:asterisk "$AST_DIR"
    chmod 0644 "$AST_DIR"/*.conf
    chmod 0640 "$AST_DIR/pjsip.conf"
    chown -R asterisk:asterisk /var/log/asterisk /var/run/asterisk /var/lib/asterisk
else
    chmod 0644 "$AST_DIR"/*.conf
    chmod 0640 "$AST_DIR/pjsip.conf"
fi

uci set asterisk.general.enabled='1'
uci set asterisk.general.log_stderr='1'
uci set asterisk.general.log_stdout='1'
uci commit asterisk

/etc/init.d/asterisk enable
/etc/init.d/asterisk restart
for _i in 1 2 3 4 5 6 7 8; do
    [ -S /var/run/asterisk/asterisk.ctl ] && break
    sleep 1
done
asterisk -rx "pjsip show transports"
asterisk -rx "pjsip show endpoints"
asterisk -rx "cdr show status"
