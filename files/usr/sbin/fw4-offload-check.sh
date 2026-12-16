#!/bin/sh
# Recalibrate firewall4 after the WAN PPPoE interface is recreated.
set -u

log() {
	logger -t fw4-offload-check "$*"
}

[ "${ACTION:-}" = "ifup" ] || exit 0
[ "${INTERFACE:-}" = "wan" ] || exit 0
[ "$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null)" = "1" ] || exit 0
[ "$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null)" = "1" ] || exit 0
[ -x /sbin/fw4 ] || exit 0
command -v ubus >/dev/null 2>&1 || exit 0
command -v jsonfilter >/dev/null 2>&1 || exit 0
command -v nft >/dev/null 2>&1 || exit 0

# Serialize concurrent netifd notifications; a duplicate ifup must not
# race another firewall reload.
LOCK_DIR=/var/run/fw4-offload-check.lock
mkdir "$LOCK_DIR" 2>/dev/null || exit 0
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT HUP INT TERM

sleep 2
status="$(ubus call network.interface "$INTERFACE" status 2>/dev/null)" || {
	log "cannot read WAN status; leaving firewall state unchanged"
	exit 1
}
proto="$(printf '%s' "$status" | jsonfilter -e '@.proto' 2>/dev/null)"
l3dev="$(printf '%s' "$status" | jsonfilter -e '@.l3_device' 2>/dev/null)"
wan_device="$(printf '%s' "$status" | jsonfilter -e '@.device' 2>/dev/null)"
[ "$proto" = "pppoe" ] || exit 0
[ -n "$l3dev" ] || {
	log "PPPoE is not ready after ifup; waiting for the next WAN ifup event"
	exit 0
}
[ -n "$wan_device" ] || {
	log "PPPoE status has no lower device; cannot verify the WAN flowtable path"
	exit 1
}

# Resolve VLAN/bridge lower links to the physical WAN port (e.g. pon0.69 -> pon0).
wan_root="$wan_device"
while [ -d "/sys/class/net/$wan_root" ]; do
	lower_dev=""
	for lower in /sys/class/net/"$wan_root"/lower_*; do
		[ -e "$lower" ] || continue
		lower_dev="${lower##*/lower_}"
		break
	done
	[ -n "$lower_dev" ] || break
	wan_root="$lower_dev"
done

# A PPPoE redial creates a new L3 netdev/session. Re-render fw4 only after
# netifd reports the new L3 device, so the device resolver probes live links.
if ! /sbin/fw4 reload; then
	log "fw4 reload failed after PPPoE ifup (l3_device=$l3dev)"
	exit 1
fi

table="$(nft list flowtable inet fw4 ft 2>/dev/null)" || table=""
if ! printf '%s\n' "$table" | grep -Eq 'flags[[:space:]]+offload'; then
	log "WARNING: flowtable inet fw4 ft is missing flags offload after PPPoE calibration (l3_device=$l3dev)"
	exit 1
fi
if ! printf '%s\n' "$table" | grep -Fq "$wan_root"; then
	log "WARNING: flowtable ft has flags offload but omits WAN lower device $wan_root (l3_device=$l3dev)"
	exit 1
fi

log "PPPoE calibration complete: flowtable ft includes WAN device $wan_root and retains flags offload (l3_device=$l3dev)"
exit 0
