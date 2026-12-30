#!/bin/sh
set -e
SSID="$1"; PASS="$2"; DL="${3:-250000}"; UL="${4:-300000}"
if command -v apk >/dev/null 2>&1; then
  apk update && apk add luci-app-sqm sqm-scripts
  apk info | grep wpad || true
elif command -v opkg >/dev/null 2>&1; then
  opkg update && opkg install luci-app-sqm sqm-scripts
  opkg list-installed | grep wpad || true
fi
for i in $(uci show wireless | grep "=wifi-iface" | cut -d= -f1); do
  if [ -n "$SSID" ] && [ "$SSID" != "KEEP" ]; then
    uci set "$i.ssid=$SSID"
    [ -n "$PASS" ] && uci set "$i.key=$PASS"
  fi
  uci set "$i.encryption=psk2"
  uci set "$i.ieee80211r=1"; uci set "$i.ft_over_ds=0"; uci set "$i.ft_psk_generate_local=1"
  uci set "$i.mobility_domain=a1b2"; uci set "$i.ieee80211k=1"; uci set "$i.bss_transition=1"
  uci set "$i.disassoc_low_ack=0"; uci -q delete "$i.ocv" || true
done
for r in $(uci show wireless | grep "=wifi-device" | cut -d= -f1); do
  band=$(uci -q get "$r.band"); uci set "$r.disabled=0"
  if [ "$band" = "2g" ]; then uci set "$r.channel=6"; uci set "$r.htmode=HE20"
  elif [ "$band" = "5g" ]; then uci set "$r.channel=36"; uci set "$r.htmode=HE80"; fi
done
uci commit wireless; wifi reload || true
WAN_IF=$(ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')
[ -z "$WAN_IF" ] && WAN_IF="wan"
[ -z "$(uci -q show sqm.@queue[0])" ] && uci add sqm queue >/dev/null
uci set sqm.@queue[0].enabled='1'; uci set sqm.@queue[0].interface="$WAN_IF"
uci set sqm.@queue[0].download="$DL"; uci set sqm.@queue[0].upload="$UL"
uci set sqm.@queue[0].qdisc='cake'; uci set sqm.@queue[0].script='piece_of_cake.qos'
uci set sqm.@queue[0].linklayer='ethernet'; uci set sqm.@queue[0].overhead='44'
uci commit sqm; /etc/init.d/sqm enable; /etc/init.d/sqm restart
uci set firewall.@defaults[0].flow_offloading='0'
uci set firewall.@defaults[0].flow_offloading_hw='0'
uci commit firewall; /etc/init.d/firewall restart
tc qdisc show | grep cake || true