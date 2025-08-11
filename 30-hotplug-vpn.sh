#!/bin/sh
# vpn killswitch + policy routing for vpnlan -> tun1
# check logread for the killswitch messages
# logread -f | grep vpn-killswitch


VPN_LAN_IF_NAME="Second_VPN_LAN"
VPN_DEV="tun1"
VPN_IF_DEV="Second_VPN"
VPN_SRC_NET="192.168.3.0/24"
TABLE_ID=201
FW_FORWARD="${VPN_LAN_IF_NAME}_to_vpn"
FW_DNSRULE="${VPN_LAN_IF_NAME}_block_dns"

# only act on vpn events
[ "${INTERFACE}" = "${VPN_IF_DEV}" ] || [ "${INTERFACE}" = "${VPN_DEV}" ] || [ "${DEVICE}" = "${VPN_DEV}" ] || exit 0

get_vpn_peer() {
  ip -4 route show dev "${VPN_DEV}" | awk '/via/ {print $3; exit}'
}

case "${ACTION}" in
  ifup|ifupdate|ifreloaded)
    # ensure firewall entries exist (LUCI-friendly 'enabled' options)
    if [ -z "$(uci -q get firewall.${FW_FORWARD}.src)" ]; then
      uci set firewall.${FW_FORWARD}=forwarding
      uci set firewall.${FW_FORWARD}.src="$VPN_LAN_IF_NAME"
      uci set firewall.${FW_FORWARD}.dest='US_VPN'
      uci set firewall.${FW_FORWARD}.enabled='0'
    fi
    if [ -z "$(uci -q get firewall.${FW_DNSRULE}.name)" ]; then
      uci set firewall.${FW_DNSRULE}=rule
      uci set firewall.${FW_DNSRULE}.name='Block-US_VPN_LAN-DNS-when-vpn-down'
      uci set firewall.${FW_DNSRULE}.src="$VPN_LAN_IF_NAME"
      uci set firewall.${FW_DNSRULE}.proto='tcp udp'
      uci set firewall.${FW_DNSRULE}.dest_port='53'
      uci set firewall.${FW_DNSRULE}.target='REJECT'
      uci set firewall.${FW_DNSRULE}.family='ipv4'
      uci set firewall.${FW_DNSRULE}.enabled='1'
    fi
    uci commit firewall

    # small wait
    sleep 1

    # remove def1 routes if OpenVPN inserted them (prevent hijack of main table)
    ip route del 0.0.0.0/1 dev "${VPN_DEV}" 2>/dev/null || true
    ip route del 128.0.0.0/1 dev "${VPN_DEV}" 2>/dev/null || true

    # create policy table route for vpn traffic
    VPN_PEER="$(get_vpn_peer)"
    ip route flush table "${TABLE_ID}" >/dev/null 2>&1 || true
    if [ -n "${VPN_PEER}" ]; then
      ip route add default via "${VPN_PEER}" dev "${VPN_DEV}" table "${TABLE_ID}" 2>/dev/null || ip route add default dev ${VPN_DEV} table ${TABLE_ID}
    else
      ip route add default dev ${VPN_DEV} table ${TABLE_ID} 2>/dev/null || true
    fi

    # add ip rule (if not present)
    ip rule show | grep -q "from ${VPN_SRC_NET} lookup ${TABLE_ID}" || \
      ip rule add from ${VPN_SRC_NET} lookup ${TABLE_ID} priority 1000

    # enable vpnlan->vpn forwarding and disable DNS-block so vpnlan uses vpn
    uci set firewall.${FW_FORWARD}.enabled='1'
    uci set firewall.${FW_DNSRULE}.enabled='0'
    uci commit firewall
    /etc/init.d/firewall reload
    /etc/init.d/dnsmasq restart
    logger -t vpn-killswitch "${VPN_DEV} up: routing policy added (table ${TABLE_ID}), enabled ${FW_FORWARD}, disabled ${FW_DNSRULE}"
    ;;
  ifdown|ifdel)
    # disable firewall forwarding and re-enable DNS-block
    uci set firewall.${FW_FORWARD}.enabled='0'
    uci set firewall.${FW_DNSRULE}.enabled='1'
    uci commit firewall
    /etc/init.d/firewall reload

    # remove policy rule and flush table routes
    ip rule del from ${VPN_SRC_NET} lookup ${TABLE_ID} 2>/dev/null || true
    ip route flush table ${TABLE_ID} >/dev/null 2>&1 || true

    /etc/init.d/dnsmasq restart
    logger -t vpn-killswitch "${VPN_DEV} down: removed policy routing, disabled ${FW_FORWARD}, enabled ${FW_DNSRULE}"
    ;;
  *)
    ;;
esac