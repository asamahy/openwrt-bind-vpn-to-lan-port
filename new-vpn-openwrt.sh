#!/usr/bin/env sh

# Variables
VPN_LAN_IF_NAME="Second_VPN_LAN"
VPN_DEV="tun1"
VPN_IF_DEV="Second_VPN"
VPN_IF_IPADDR="192.168.3.1"
VPN_IF_MASK="255.255.255.0"
BRIDGE_PORT="lan3"
BRIDGE_NAME="br-secondvpn"


## configure the new interfaces
## LAN Bridge
sid=$(uci add network device)
uci set network."$sid".name="$BRIDGE_NAME"
uci set network."$sid".type='bridge'
uci add_list network."$sid".ports="$BRIDGE_PORT"

# Configure the VPN LAN interface
uci set network."$VPN_LAN_IF_NAME"='interface'
uci set network."$VPN_LAN_IF_NAME".device="$BRIDGE_NAME"
uci set network."$VPN_LAN_IF_NAME".proto='static'
uci set network."$VPN_LAN_IF_NAME".ipaddr="$VPN_IF_IPADDR"
uci set network."$VPN_LAN_IF_NAME".netmask="$VPN_IF_MASK"

# Configure the VPN device (tun) interface
uci set network."$VPN_IF_DEV"='interface'
uci set network."$VPN_IF_DEV".ifname="$VPN_DEV"
uci set network."$VPN_IF_DEV".proto='none'

uci commit network
service network reload

# configure the firewall for the new VPN interface
# VPN zone: tun1
unset "$sid"
sid=$(uci add firewall zone)
uci set firewall."$sid".name="$VPN_IF_DEV"
uci add_list firewall."$sid".network="$VPN_IF_DEV"
uci add_list firewall."$sid".device="$VPN_DEV"
uci set firewall."$sid".input='REJECT'
uci set firewall."$sid".output='ACCEPT'
uci set firewall."$sid".forward='REJECT'
uci set firewall."$sid".masq='1'
uci set firewall."$sid".mtu_fix='1'

# vpn-bound Bridge Port zone
# This zone is for the bridge port that connects to the VPN LAN
unset "$sid"
sid=$(uci add firewall zone)
uci set firewall."$sid".name="$VPN_LAN_IF_NAME"
uci add_list firewall."$sid".network="$VPN_LAN_IF_NAME"
uci set firewall."$sid".input='ACCEPT'
uci set firewall."$sid".output='ACCEPT'
uci set firewall."$sid".forward='REJECT'

# Second_VPNlan -> vpn device forwarding (disabled by default; hotplug enables it)
unset "$sid"
sid=$(uci add firewall forwarding)
uci set firewall."$sid".name='Second_VPN_LAN_to_vpn'
uci set firewall."$sid".src="$VPN_LAN_IF_NAME"
uci set firewall."$sid".dest="$VPN_IF_DEV"
uci set firewall."$sid".enabled='0'

# Kill-switch DNS block (enabled by default; hotplug disables it when VPN is up)
unset "$sid"
sid=$(uci add firewall rule)
uci set firewall."$sid".name='Block-Second_VPN_LAN-DNS-when-vpn-down'
uci set firewall."$sid".src="$VPN_LAN_IF_NAME"
uci set firewall."$sid".proto='tcp udp'
uci set firewall."$sid".dest_port='53'
uci set firewall."$sid".target='REJECT'
uci set firewall."$sid".family='ipv4'
uci set firewall."$sid".enabled='1'

# Commit firewall changes
uci commit firewall
service firewall reload

# DHCP configuration for the new VPN LAN
uci set dhcp."$VPN_LAN_IF_NAME"=dhcp
uci set dhcp."$VPN_LAN_IF_NAME".interface='Second_VPN_LAN'
uci set dhcp."$VPN_LAN_IF_NAME".start='100'
uci set dhcp."$VPN_LAN_IF_NAME".limit='150'
uci set dhcp."$VPN_LAN_IF_NAME".leasetime='12h'
uci add_list dhcp."$VPN_LAN_IF_NAME".dhcp_option='6,8.8.8.8,1.1.1.1'

uci commit dhcp
# Restart services to apply changes
service firewall reload
service network reload
service dnsmasq reload
# End of script
echo "VPN interface $VPN_LAN_IF_NAME configured successfully with device $VPN_DEV and IP $VPN_IF_IPADDR."
echo "Firewall and DHCP settings updated for $VPN_LAN_IF_NAME."
echo "Please check the configurations in /etc/config/network, /etc/config/firewall, and /etc/config/dhcp."
exit 0