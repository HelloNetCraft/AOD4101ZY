#!/bin/sh
# ==============================================================================
# Real Cellular Status Collector (Zero Fake Fallbacks, Sequential AT Queries)
# Target: MediaTek MT6890 / T750 + Quectel RG500L-ARS (mipc_wan_cli)
# ==============================================================================

OUT_JSON="/tmp/cellular_status.json"
TMP_JSON="/tmp/cellular_status.json.tmp"

at_cmd() {
    mipc_wan_cli --at_cmd="$1" 2>/dev/null | tr -d '\r'
}

COPS_RAW=$(at_cmd "AT+COPS?" | grep '+COPS:' | head -n 1)
ERAT_RAW=$(at_cmd "AT+ERAT?" | grep '+ERAT:' | head -n 1)
CESQ_RAW=$(at_cmd "AT+CESQ" | grep '+CESQ:' | head -n 1)
CSQ_RAW=$(at_cmd "AT+CSQ" | grep '+CSQ:' | head -n 1)
EDM3_RAW=$(at_cmd "AT+EDMFAPP=6,3" | grep '+EDMFAPP:' | head -n 1)
EDM10_RAW=$(at_cmd "AT+EDMFAPP=6,10" | grep -E '"LTE PCC"|"NR PCC"' | head -n 1)
CGD_RAW=$(at_cmd "AT+CGDCONT?" | grep -E '^\+CGDCONT: [01],' | head -n 1)

CARRIER=$(echo "$COPS_RAW" | awk -F'"' '{print $2}')
ACT=$(echo "$COPS_RAW" | awk -F',' '{print $NF}' | tr -d ' ')
APN=$(echo "$CGD_RAW" | awk -F'"' '{print $4}')

RAT_STR="Unknown"
case "$ACT" in
    7)  RAT_STR="4G LTE" ;;
    11|12|13) RAT_STR="5G NR" ;;
    2|4|5|6) RAT_STR="3G UMTS" ;;
esac

RSRP_VAL="null"
RSRQ_VAL="null"
SINR_VAL="null"
RSSI_DBM="null"

# Parse CSQ -> RSSI dBm
CSQ_IDX=$(echo "$CSQ_RAW" | sed -n 's/.*+CSQ: *\([0-9]*\),.*/\1/p')
if [ -n "$CSQ_IDX" ] && [ "$CSQ_IDX" -lt 32 ] 2>/dev/null; then
    RSSI_DBM=$(( -113 + (CSQ_IDX * 2) ))
fi

# Parse CESQ slots (1-based after colon):
#   5G NR: slot 7=RSRP(-156+v), slot 8=RSRQ(-43+v/2), slot 9=SINR(-23.5+v/2)
#   4G LTE: slot 5=RSRQ(-19.5+v/2); RSRP comes from AT+EDMFAPP=6,10 field 10
CESQ_VALS=$(echo "$CESQ_RAW" | sed 's/.*+CESQ: *//')
if [ -n "$CESQ_VALS" ]; then
    S5=$(echo "$CESQ_VALS" | cut -d, -f5 | tr -d ' ')
    S7=$(echo "$CESQ_VALS" | cut -d, -f7 | tr -d ' ')
    S8=$(echo "$CESQ_VALS" | cut -d, -f8 | tr -d ' ')
    S9=$(echo "$CESQ_VALS" | cut -d, -f9 | tr -d ' ')

    if [ -n "$S7" ] && [ "$S7" != "255" ] && [ "$S7" -le 126 ] 2>/dev/null; then
        RSRP_VAL=$(( -156 + S7 ))
        [ -n "$S8" ] && [ "$S8" != "255" ] && RSRQ_VAL=$(awk "BEGIN{printf \"%.1f\", -43 + ($S8 / 2)}")
        [ -n "$S9" ] && [ "$S9" != "255" ] && SINR_VAL=$(awk "BEGIN{printf \"%.1f\", -23.5 + ($S9 / 2)}")
    elif [ -n "$S5" ] && [ "$S5" != "255" ] 2>/dev/null; then
        RSRQ_VAL=$(awk "BEGIN{printf \"%.1f\", -19.5 + ($S5 / 2)}")
        EDM_RSRP=$(echo "$EDM10_RAW" | awk -F',' '{print $10}' | tr -d ' ')
        case "$EDM_RSRP" in
            -[0-9]*) RSRP_VAL="$EDM_RSRP" ;;
        esac
    fi
fi

# Detect active cellular interface dynamically
WAN_DEV=""
IPV4_ADDR=""
IPV6_ADDR=""
for i in $(seq 0 20); do
    d="ccmni${i}"
    V4=$(ip -4 addr show dev "$d" scope global 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -n 1)
    V6=$(ip -6 addr show dev "$d" scope global 2>/dev/null | awk '/inet6 /{print $2}' | cut -d/ -f1 | head -n 1)
    if [ -n "$V4" ] || [ -n "$V6" ]; then
        WAN_DEV="$d"
        IPV4_ADDR="$V4"
        IPV6_ADDR="$V6"
        break
    fi
done
if [ -z "$IPV4_ADDR" ] && ip route show default 2>/dev/null | grep -q 'dev 464-clatd'; then
    CLAT_V4=$(ip -4 addr show dev 464-clatd 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -n 1)
    [ -n "$CLAT_V4" ] && IPV4_ADDR="${CLAT_V4} (464XLAT)"
fi

UP_SEC=$(cut -d. -f1 /proc/uptime 2>/dev/null | cut -d' ' -f1)
[ -z "$UP_SEC" ] && UP_SEC=0
UP_HOURS=$(( UP_SEC / 3600 ))
UP_MINS=$(( (UP_SEC % 3600) / 60 ))

cat << EOT > "$TMP_JSON"
{
  "carrier": "${CARRIER:-}",
  "rat": "${RAT_STR}",
  "apn": "${APN:-}",
  "wan_dev": "${WAN_DEV:-}",
  "ipv4": "${IPV4_ADDR:-}",
  "ipv6": "${IPV6_ADDR:-}",
  "rsrp_dbm": ${RSRP_VAL},
  "rsrq_db": ${RSRQ_VAL},
  "sinr_db": ${SINR_VAL},
  "rssi_dbm": ${RSSI_DBM},
  "edmfapp_6_3": "${EDM3_RAW}",
  "erat_raw": "${ERAT_RAW}",
  "uptime": "${UP_HOURS}h ${UP_MINS}m"
}
EOT
mv "$TMP_JSON" "$OUT_JSON"
