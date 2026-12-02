#!/bin/sh
# Read-only snapshot for XG-040G-MD nft flowtable / Airoha PPE diagnosis.
set -u

OUT="${1:-/tmp/xg040md-ppe-$(date +%Y%m%d-%H%M%S).log}"
umask 077
mkdir -p "$(dirname "$OUT")" || exit 1

section() {
  printf '\n===== %s =====\n' "$1"
}

run() {
  label="$1"
  shift
  section "$label"
  printf '$'
  printf ' %s' "$@"
  printf '\n'
  "$@" 2>&1 || printf '[command exit=%s]\n' "$?"
}

{
  section "capture metadata"
  date '+%Y-%m-%dT%H:%M:%S%z'
  uname -a
  printf 'model='
  cat /tmp/sysinfo/model 2>/dev/null || true
  printf 'board='
  cat /tmp/sysinfo/board_name 2>/dev/null || true

  section "flow offload UCI"
  uci -q show firewall | grep -E 'flow_offloading|flow_offloading_hw|defaults' || true

  run "nft flowtables" nft list flowtables
  section "nft flow-related rules"
  nft list ruleset 2>&1 | grep -Ei -C 2 'flowtable|flow add|offload' || true

  section "conntrack offload flags"
  if command -v conntrack >/dev/null 2>&1; then
    conntrack -L -o extended 2>&1 |
      grep -E '\[OFFLOAD\]|\[HW_OFFLOAD\]' |
      head -n 200 || true
  else
    echo "conntrack utility not installed"
  fi

  for item in config bind entries bind_rate; do
    path="/sys/kernel/debug/ppe/$item"
    section "PPE debugfs: $item"
    if [ -r "$path" ]; then
      cat "$path" 2>&1
    else
      echo "unavailable: $path (debugfs may be unmounted or driver lacks this node)"
    fi
  done

  run "ip -s -d link" ip -s -d link show
  run "ip -4 route" ip -4 route show table all
  run "ip -6 route" ip -6 route show table all

  section "selected Ethernet statistics"
  for dev in eth0 pon0 lan1 lan2 lan3 lan4 pppoe-wan; do
    [ -e "/sys/class/net/$dev" ] || continue
    echo "--- $dev ---"
    ip -s -d link show dev "$dev" 2>&1
    if command -v ethtool >/dev/null 2>&1; then
      ethtool -S "$dev" 2>&1 |
        grep -Ei 'drop|err|ppe|npu|rx|tx|queue' |
        head -n 100 || true
    fi
  done

  section "CPU softirqs and relevant interrupts"
  cat /proc/softirqs 2>/dev/null || true
  grep -Ei 'airoha|npu|ppe|qdma|pon|gdm|fe' /proc/interrupts 2>/dev/null || true

  section "kernel log"
  dmesg 2>&1 | grep -Ei 'airoha|npu|ppe|flow.?offload|flowtable|pppoe|watchdog|timeout|reset' |
    tail -n 300 || true
} > "$OUT" 2>&1

chmod 0600 "$OUT"
printf 'PPE diagnostic snapshot saved: %s\n' "$OUT"
printf 'This script is read-only; it does not change firewall, flowtable, or PPE settings.\n'
