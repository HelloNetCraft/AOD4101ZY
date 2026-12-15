#!/bin/sh
# 464xlat.sh - Device-Adapted 464xlat CLAT Protocol Handler
# Based on OpenWrt netifd 464xlat.sh + prelocal routing + MTU 1400 / MSS 1340 fix

[ -n "$INCLUDE_ONLY" ] || {
	. /lib/functions.sh
	. /lib/functions/network.sh
	. ../netifd-proto.sh
	init_proto "$@"
}

proto_464xlat_setup() {
	local cfg="$1"
	local iface="$2"
	local link="464-$cfg"

	local ip6addr ip6prefix tunlink zone
	json_get_vars ip6addr ip6prefix tunlink zone

	[ "$zone" = "-" ] && zone=""

	( proto_add_host_dependency "$cfg" "::" "$tunlink" )

	if [ -z "$tunlink" ] && ! network_find_wan6 tunlink; then
		proto_notify_error "$cfg" "NO_WAN_LINK"
		return
	fi
	network_get_device tundev "$tunlink"

	ip6addr=$(464xlatcfg "$link" "$tundev" "$ip6prefix" 192.0.0.1 $ip6addr)
	if [ -z "$ip6addr" ]; then
		proto_notify_error "$cfg" "CLAT_CONFIG_FAILED"
		return
	fi

	ip -6 rule del from all lookup local 2>/dev/null
	ip -6 rule add from all lookup local pref 1 2>/dev/null
	ip -6 rule add to "$ip6addr" lookup prelocal pref 0 2>/dev/null
	echo "$ip6addr" > /tmp/464-$cfg-anycast

	ip -6 route replace "$ip6addr" dev "$link" table prelocal 2>/dev/null
	ip link set dev "$link" mtu 1400 2>/dev/null
	ip route replace default dev "$link" src 192.0.0.1 metric 2048 2>/dev/null
	echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null
	echo 1 > /proc/sys/net/ipv6/conf/all/forwarding 2>/dev/null

	iptables -C FORWARD -i br0 -o "$link" -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i br0 -o "$link" -j ACCEPT
	iptables -C FORWARD -i "$link" -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i "$link" -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
	iptables -t nat -C POSTROUTING -o "$link" -j MASQUERADE 2>/dev/null || iptables -t nat -I POSTROUTING 1 -o "$link" -j MASQUERADE
	iptables -t mangle -C FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1340 2>/dev/null || iptables -t mangle -I FORWARD 1 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1340
	iptables -t mangle -C POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1340 2>/dev/null || iptables -t mangle -I POSTROUTING 1 -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss 1340

	if command -v switch >/dev/null 2>&1; then
		if switch an8855 acl get en 2>/dev/null | grep -qi 'Enable'; then
			switch an8855 acl set en 0 2>/dev/null
		fi
	fi

	proto_init_update "$link" 1
	proto_add_ipv4_route "0.0.0.0" 0 "" "" 2048
	proto_add_ipv6_route $ip6addr 128 "" "" "" "" 128

	proto_add_data
	[ -n "$zone" ] && json_add_string zone "$zone"
	proto_close_data
	proto_send_update "$cfg"
}

proto_464xlat_teardown() {
	local cfg="$1"
	local link="464-$cfg"

	[ -f /tmp/464-$cfg-anycast ] || return
	local ip6addr=$(cat /tmp/464-$cfg-anycast)

	464xlatcfg "$link"

	rm -rf /tmp/464-$cfg-anycast
	[ -n "$ip6addr" ] && {
		ip -6 route del "$ip6addr" dev "$link" table prelocal 2>/dev/null
		ip -6 rule del to "$ip6addr" lookup prelocal 2>/dev/null
	}

	if [ -z "$(ls /tmp/464-*-anycast 2>&-)" ]; then
		ip -6 rule del from all lookup local 2>/dev/null
		ip -6 rule add from all lookup local pref 0 2>/dev/null
	fi
}

proto_464xlat_init_config() {
	no_device=1
	available=1

	proto_config_add_string "ip6prefix"
	proto_config_add_string "ip6addr"
	proto_config_add_string "tunlink"
	proto_config_add_string "zone"
}

[ -n "$INCLUDE_ONLY" ] || {
	add_protocol 464xlat
}
