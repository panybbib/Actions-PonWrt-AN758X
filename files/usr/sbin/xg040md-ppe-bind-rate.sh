#!/bin/sh
# Runtime-only PPE bind-rate helper. Does not change UCI or boot defaults.
# Recommended A/B value: 5 pps for both L2B and L3. With firewall4 flow
# offloading disabled, this threshold does not create or enable flow entries.
set -eu
NODE=/sys/kernel/debug/ppe/bind_rate
usage() {
	echo "Usage: $0 show | set <pps> | set <l2b-pps> <l3-pps> | default" >&2
	exit 2
}
[ -r "$NODE" ] || {
	echo "PPE bind_rate is unavailable; mount debugfs and initialize hardware flow offload first." >&2
	exit 1
}
valid() {
	case "$1" in ''|*[!0-9]*) return 1 ;; esac
	[ "$1" -le 65535 ]
}
case "${1:-}" in
	show)
		cat "$NODE"
		;;
	set)
		case "$#" in
			2) valid "$2" || usage; printf '%s\n' "$2" > "$NODE" ;;
			3) valid "$2" && valid "$3" || usage; printf '%s %s\n' "$2" "$3" > "$NODE" ;;
			*) usage ;;
		esac
		cat "$NODE"
		;;
	default)
		printf '5 5\n' > "$NODE"
		cat "$NODE"
		;;
	*)
		usage
		;;
esac
