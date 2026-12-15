#!/bin/sh
set -u
section(){ echo; echo "===== $* ====="; }
section "System"; uname -a; grep -E 'processor|model name|CPU architecture' /proc/cpuinfo 2>/dev/null || true; free -h 2>/dev/null || free
section "Flash and UBI"; cat /proc/mtd 2>/dev/null || true; dmesg 2>/dev/null | grep -Ei 'nand|spi-nand|flash|ecc|ubi|ubifs' | tail -100 || true; command -v ubinfo >/dev/null 2>&1 && ubinfo -a 2>/dev/null || true
section "Airoha NPU / Ethernet / PHY"; dmesg 2>/dev/null | grep -Ei 'airoha|en7581|en8811|npu|ppe|frame engine|firmware' | tail -160 || true; lsmod 2>/dev/null | grep -Ei 'airoha|npu|ppe|en8811' || true; find /lib/firmware/airoha -maxdepth 2 -type f -ls 2>/dev/null || true
section "Interfaces"; ip -br link 2>/dev/null || ip link; ip -br addr 2>/dev/null || ip addr; ip -s link 2>/dev/null || true
section "Ethernet stats"
for dev in $(ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | cut -d@ -f1); do
 command -v ethtool >/dev/null 2>&1 || break; echo "--- $dev ---"; ethtool "$dev" 2>/dev/null | grep -E 'Speed:|Duplex:|Link detected:' || true; ethtool -k "$dev" 2>/dev/null | grep -Ei 'generic-receive-offload|large-receive-offload|rx-gro-list|tcp-segmentation-offload|generic-segmentation-offload' || true; ethtool -S "$dev" 2>/dev/null | grep -Ei 'drop|error|miss|ppe|offload|rx_packets|tx_packets' | head -80 || true
done
section "PPPoE / IPv6"; ubus call network.interface.wan status 2>/dev/null || true; ubus call network.interface.wan6 status 2>/dev/null || true; logread 2>/dev/null | grep -Ei 'ppp|pppd|netifd|odhcp6c|odhcpd' | tail -100 || true
section "nft flow offload"; nft list flowtables 2>/dev/null || true; nft list ruleset 2>/dev/null | grep -n -E 'flowtable|flow add|flow offload' || true
section "PPE debugfs"
if [ -d /sys/kernel/debug/ppe ]; then for f in /sys/kernel/debug/ppe/bind_rate /sys/kernel/debug/ppe/bind /sys/kernel/debug/ppe/entries; do [ -r "$f" ] && { echo "--- $f ---"; head -100 "$f"; }; done; else echo "PPE debugfs not mounted; not mounted by this script."; fi
section "Temperatures"; for f in /sys/class/thermal/thermal_zone*/type /sys/class/thermal/thermal_zone*/temp; do [ -r "$f" ] && echo "$f: $(cat "$f")"; done
echo "Read-only diagnostic completed."
