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
[ "$proto" = "pppoe" ] || exit 0
[ -n "$l3dev" ] || {
	log "PPPoE is not ready after ifup; waiting for the next WAN ifup event"
	exit 0
}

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

log "PPPoE calibration complete: flowtable ft retains flags offload (l3_device=$l3dev)"
exit 0
