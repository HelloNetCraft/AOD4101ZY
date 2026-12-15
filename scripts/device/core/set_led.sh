#!/bin/sh
# ==============================================================================
# Zyxel NR7002 / AOD4101ZYR RGB GPIO LED Control Utility
# Controls: /sys/class/leds/led_5g_{red,green,blue}
# ==============================================================================

set_led() {
    local red="$1" green="$2" blue="$3" trigger="${4:-none}"
    for color_pair in "led_5g_red:$red" "led_5g_green:$green" "led_5g_blue:$blue"; do
        name="${color_pair%%:*}"
        val="${color_pair##*:}"
        base="/sys/class/leds/$name"
        if [ -d "$base" ]; then
            [ -w "$base/trigger" ] && echo "$trigger" > "$base/trigger" 2>/dev/null || true
            [ -w "$base/brightness" ] && echo "$val" > "$base/brightness" 2>/dev/null || true
        fi
    done
}

case "$1" in
    blue|b)      set_led 0 0 255 none ;;
    green|g)     set_led 0 255 0 none ;;
    cyan|c)      set_led 0 255 255 none ;;
    amber|y)     set_led 128 255 0 none ;;
    red|r)       set_led 255 0 0 none ;;
    blink-red)   set_led 255 0 0 timer ;;
    off)         set_led 0 0 0 none ;;
    *)
        echo "Usage: $0 {green|blue|cyan|amber|red|blink-red|off}"
        exit 1
        ;;
esac
exit 0
