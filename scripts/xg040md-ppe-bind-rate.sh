#!/bin/sh
# Temporary AN7581 PPE bind-rate control for measured A/B tests.
# Changes live PPE registers only; it does not write UCI or boot-time config.
set -eu

DEBUG_DIR=/sys/kernel/debug
PPE_DIR="$DEBUG_DIR/ppe"
RATE_FILE="$PPE_DIR/bind_rate"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

usage() {
  cat <<'EOF'
Usage:
  xg040md-ppe-bind-rate.sh show
  xg040md-ppe-bind-rate.sh set <l2b> [l3]
  xg040md-ppe-bind-rate.sh default

Values are decimal 0..65535. If l3 is omitted, the same value is applied
to L2B and L3. "default" writes the driver's normal 30/30 pps thresholds.

The setting is volatile. Re-run after PPE/hardware-offload reinitialization.
Do not persist a low threshold until it has passed device-specific A/B tests.
EOF
}

is_uint16() {
  case "$1" in
    ''|*[!0-9]*) return 1 ;;
  esac
  [ "${#1}" -le 5 ] || return 1
  [ "$1" -le 65535 ] 2>/dev/null
}

ensure_root() {
  [ "$(id -u)" = 0 ] || die "run as root"
}

ensure_debugfs() {
  mkdir -p "$DEBUG_DIR"
  if ! grep -qE '^[^ ]+ /sys/kernel/debug debugfs([[:space:]]|$)' /proc/mounts; then
    mount -t debugfs debugfs "$DEBUG_DIR" || die "cannot mount debugfs"
  fi
  [ -r "$RATE_FILE" ] || die "$RATE_FILE is absent; check the Airoha PPE driver and hardware-offload initialization"
}

show_rate() {
  cat "$RATE_FILE"
}

set_rate() {
  l2b="$1"
  l3="$2"
  is_uint16 "$l2b" || die "invalid L2B value: $l2b (expected 0..65535)"
  is_uint16 "$l3" || die "invalid L3 value: $l3 (expected 0..65535)"
  old="$(cat "$RATE_FILE")"
  printf '%s %s\n' "$l2b" "$l3" > "$RATE_FILE" || die "PPE register write failed"
  new="$(cat "$RATE_FILE")"
  echo "Previous:"
  printf '%s\n' "$old"
  echo "Current:"
  printf '%s\n' "$new"
}

[ "$#" -ge 1 ] || { usage; exit 2; }
case "$1" in
  -h|--help|help)
    usage
    exit 0
    ;;
esac

ensure_root
ensure_debugfs

case "$1" in
  show)
    [ "$#" -eq 1 ] || { usage; exit 2; }
    show_rate
    ;;
  set)
    case "$#" in
      2) set_rate "$2" "$2" ;;
      3) set_rate "$2" "$3" ;;
      *) usage; exit 2 ;;
    esac
    ;;
  default)
    [ "$#" -eq 1 ] || { usage; exit 2; }
    set_rate 30 30
    ;;
  *)
    usage
    exit 2
    ;;
esac
