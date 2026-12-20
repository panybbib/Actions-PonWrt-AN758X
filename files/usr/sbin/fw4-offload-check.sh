#!/bin/sh
# Reconcile fw4 flowtable membership after PPPoE creation or redial.
set -u

log() {
	logger -t fw4-offload-check "$*"
}

dev="${1:-${DEVICE:-}}"
iface="${2:-${INTERFACE:-wan}}"
[ "$iface" = "wan" ] || exit 0
[ "$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null)" = "1" ] || exit 0
[ "$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null)" = "1" ] || exit 0
[ -x /sbin/fw4 ] || exit 0
command -v ubus >/dev/null 2>&1 || exit 0
command -v jsonfilter >/dev/null 2>&1 || exit 0
command -v nft >/dev/null 2>&1 || exit 0

# Merge duplicate ifup/ifupdate events; never race concurrent fw4 reloads.
LOCK_DIR=/var/run/fw4-offload-check.lock
mkdir "$LOCK_DIR" 2>/dev/null || exit 0
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT HUP INT TERM

# Allow the normal firewall hotplug handler to finish before checking state.
sleep 3
status="$(ubus call "network.interface.$iface" status 2>/dev/null)" || {
	log "cannot read WAN status; leaving firewall state unchanged"
	exit 1
}
[ -n "$status" ] || {
	log "WAN status response was empty; leaving firewall state unchanged"
	exit 1
}
proto="$(printf '%s' "$status" | jsonfilter -e '@.proto' 2>/dev/null)"
l3dev="$(printf '%s' "$status" | jsonfilter -e '@.l3_device' 2>/dev/null)"
wan_device="$(printf '%s' "$status" | jsonfilter -e '@.device' 2>/dev/null)"
[ "$proto" = "pppoe" ] || exit 0
[ -n "$l3dev" ] || {
	log "PPPoE is not ready after $iface event; waiting for the next event"
	exit 0
}
[ -n "$wan_device" ] || {
	log "PPPoE status has no lower device; cannot verify WAN flowtable membership"
	exit 1
}
[ -n "$dev" ] || dev="$l3dev"

# Resolve VLAN/bridge lower links to the physical WAN netdev (e.g. pon0.69 -> pon0).
wan_root="$wan_device"
hops=0
while [ "$hops" -lt 8 ] && [ -d "/sys/class/net/$wan_root" ]; do
	lower_dev=""
	for lower in /sys/class/net/"$wan_root"/lower_*; do
		[ -e "$lower" ] || continue
		lower_dev="${lower##*/lower_}"
		break
	done
	[ -n "$lower_dev" ] || break
	wan_root="$lower_dev"
	hops=$((hops + 1))
done

flowtable="$(nft list flowtable inet fw4 ft 2>/dev/null)" || flowtable=""
needs_reload=0
if ! printf '%s\n' "$flowtable" | grep -Eq 'flags[[:space:]]+offload'; then
	needs_reload=1
fi
if ! printf '%s\n' "$flowtable" | grep -Fq "$wan_root"; then
	needs_reload=1
fi

if [ "$needs_reload" = "1" ]; then
	log "reconciling PPPoE flowtable (device=$dev lower=$wan_root l3_device=$l3dev)"
	if ! /sbin/fw4 reload; then
		log "fw4 reload failed after PPPoE event"
		exit 1
	fi
fi

flowtable="$(nft list flowtable inet fw4 ft 2>/dev/null)" || flowtable=""
if ! printf '%s\n' "$flowtable" | grep -Eq 'flags[[:space:]]+offload'; then
	log "WARNING: flowtable inet fw4 ft still lacks flags offload (device=$dev)"
	exit 1
fi
if ! printf '%s\n' "$flowtable" | grep -Fq "$wan_root"; then
	log "WARNING: flowtable ft still omits WAN lower device $wan_root (device=$dev)"
	exit 1
fi

log "PPPoE flowtable calibration complete: device=$dev lower=$wan_root l3_device=$l3dev"
exit 0
