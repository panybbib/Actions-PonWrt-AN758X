#!/usr/bin/env bash
# XG-040G-MD / AN7581 only: no MF sysctl, USB /opt automount, proxy or EIP93.
set -Eeuo pipefail
FW_AUTHOR="${FW_AUTHOR:-Pany}"
TZ="${TZ:-Asia/Shanghai}"
FW_BUILD_TIME="${FW_BUILD_TIME:-$(TZ="$TZ" date '+%Y-%m-%d %H:%M')}"
FW_DESC_SUFFIX="${FW_DESC_SUFFIX:-}"
echo "===== XG-040G-MD diy-part2 ====="
echo "author: $FW_AUTHOR; timezone: $TZ; build: $FW_BUILD_TIME"
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/99-xg040md-system <<'EOF'
#!/bin/sh
[ -s /etc/config/system ] || exit 0
uci -q set system.@system[0].hostname='PonWrt'
uci -q set system.@system[0].zonename='Asia/Shanghai'
uci -q set system.@system[0].timezone='CST-8'
uci -q commit system
exit 0
EOF
chmod 0755 files/etc/uci-defaults/99-xg040md-system
# Disable EIP-93 / cryptodev and retain the regulator-output power fallback.
if [ -f .config ]; then
  for package in kmod-crypto-hw-eip93 kmod-cryptodev libopenssl-devcrypto; do
    sed -i "/^CONFIG_PACKAGE_${package}=/d; /^# CONFIG_PACKAGE_${package} is not set$/d" .config
    printf '# CONFIG_PACKAGE_%s is not set\n' "$package" >> .config
  done
  sed -i '/^CONFIG_PACKAGE_kmod-regulator-userspace-consumer=/d; /^# CONFIG_PACKAGE_kmod-regulator-userspace-consumer is not set$/d' .config
  printf 'CONFIG_PACKAGE_kmod-regulator-userspace-consumer=y\n' >> .config
fi

# Default to software flow offload only; keep PPE hardware flow offload disabled.
cat > files/etc/uci-defaults/98-xg040md-network-offload <<'EOF'
#!/bin/sh
[ -s /etc/config/firewall ] || exit 0
uci -q set firewall.@defaults[0].flow_offloading='1'
uci -q set firewall.@defaults[0].flow_offloading_hw='0'
uci -q set firewall.@defaults[0].fullcone='0'
uci -q commit firewall
if [ -s /etc/config/network ]; then
  uci -q set network.globals.packet_steering='0'
  uci -q commit network
fi
[ -x /usr/sbin/xg040md-net-features ] && {
  /usr/sbin/xg040md-net-features eth0
  /usr/sbin/xg040md-net-features pon0
}
exit 0
EOF
chmod 0755 files/etc/uci-defaults/98-xg040md-network-offload

mkdir -p files/usr/sbin files/etc/hotplug.d/net
mkdir -p files/etc/hotplug.d/iface
chmod 0755 files/usr/sbin/fw4-offload-check.sh files/etc/hotplug.d/iface/99-fw4-offload-check
cat > files/usr/sbin/xg040md-net-features <<'EOF'
#!/bin/sh
[ -x /usr/sbin/ethtool ] || exit 0
case "$1" in
  eth0)
    [ -d /sys/class/net/eth0 ] || exit 0
    /usr/sbin/ethtool -K eth0 rx off || logger -t xg040md-net-features "failed to disable eth0 RX checksum offload"
    ;;
  pon0)
    [ -d /sys/class/net/pon0 ] || exit 0
    /usr/sbin/ethtool -K pon0 gro off || logger -t xg040md-net-features "failed to disable pon0 GRO"
    ;;
esac
exit 0
EOF
chmod 0755 files/usr/sbin/xg040md-net-features
cat > files/etc/hotplug.d/net/99-xg040md-net-features <<'EOF'
#!/bin/sh
[ "$ACTION" = add ] || exit 0
case "$INTERFACE" in
  eth0|pon0) /usr/sbin/xg040md-net-features "$INTERFACE" ;;
esac
EOF
chmod 0755 files/etc/hotplug.d/net/99-xg040md-net-features
if [ -f .config ]; then sed -i '/^CONFIG_PACKAGE_zoneinfo-asia=/d; /^# CONFIG_PACKAGE_zoneinfo-asia is not set$/d' .config; echo 'CONFIG_PACKAGE_zoneinfo-asia=y' >> .config; fi
if [ -f .config ]; then
  for package in luci-app-ramfree luci-i18n-ramfree-zh-cn; do
    sed -i "/^CONFIG_PACKAGE_${package}=/d; /^# CONFIG_PACKAGE_${package} is not set$/d" .config
    printf 'CONFIG_PACKAGE_%s=y\n' "$package" >> .config
  done
fi
RAMFREE_PKG_DIR="package/feeds/luci/luci-app-ramfree"
[ -f "$RAMFREE_PKG_DIR/Makefile" ] || RAMFREE_PKG_DIR="feeds/luci/applications/luci-app-ramfree"
[ -f "$RAMFREE_PKG_DIR/Makefile" ] || { echo "::error::luci-app-ramfree source is missing from the LuCI feed"; exit 1; }
[ -f "$RAMFREE_PKG_DIR/po/zh_Hans/ramfree.po" ] || { echo "::error::Simplified Chinese ramfree catalog is missing"; exit 1; }
echo "[OK] luci-app-ramfree and luci-i18n-ramfree-zh-cn selected."
# Omit the rolling SNAPSHOT token from the displayed firmware release name.
DESC_BODY='%D'
if [ -z "$FW_DESC_SUFFIX" ]; then FW_DESC_SUFFIX="· $FW_AUTHOR · $FW_BUILD_TIME"; fi
export FW_DESC_LINE="DISTRIB_DESCRIPTION='$DESC_BODY $FW_DESC_SUFFIX'"
export OSREL_LINE="OPENWRT_RELEASE=\"$DESC_BODY $FW_DESC_SUFFIX\""
RELEASE_TPL="package/base-files/files/etc/openwrt_release"
OSREL_TPL="package/base-files/files/usr/lib/os-release"
if [ -f "$RELEASE_TPL" ]; then grep -q '^DISTRIB_DESCRIPTION=' "$RELEASE_TPL" || { echo "::error::DISTRIB_DESCRIPTION missing"; exit 1; }; perl -i -pe 's/^DISTRIB_DESCRIPTION=.*/$ENV{FW_DESC_LINE}/' "$RELEASE_TPL"; else echo "::error::Missing $RELEASE_TPL"; exit 1; fi
if [ -f "$OSREL_TPL" ]; then grep -q '^OPENWRT_RELEASE=' "$OSREL_TPL" || { echo "::error::OPENWRT_RELEASE missing"; exit 1; }; perl -i -pe 's/^OPENWRT_RELEASE=.*/$ENV{OSREL_LINE}/' "$OSREL_TPL"; fi
mkdir -p files/usr/sbin
cat > files/usr/sbin/xg040md-runtime-check.sh <<'RUNTIME_EOF'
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
RUNTIME_EOF
cat > files/usr/sbin/xg040md-flash-info.sh <<'FLASH_EOF'
#!/bin/sh
# Read-only NAND/MTD/UBI identification; no write/erase commands.
set -u
echo "===== MTD partitions ====="; cat /proc/mtd 2>/dev/null || true
echo; echo "===== MTD geometry / ECC ====="
for d in /sys/class/mtd/mtd*; do [ -d "$d" ] || continue; echo "--- $d ---"; for f in name type size erasesize writesize subpagesize oobsize ecc_strength ecc_step_size; do [ -r "$d/$f" ] && { printf '%s=' "$f"; cat "$d/$f"; }; done; done
echo; echo "===== NAND / ECC messages ====="; dmesg 2>/dev/null | grep -Ei 'nand|spi-nand|jedec|ecc|oob|flash|ubi' | tail -200 || true
echo; echo "===== UBI metadata ====="; if command -v ubinfo >/dev/null 2>&1; then ubinfo -a 2>/dev/null || true; else echo "ubinfo not installed"; fi
echo; echo "===== UBI sysfs ====="
for d in /sys/class/ubi/ubi*; do [ -d "$d" ] || continue; echo "--- $d ---"; for f in name mtd_num volumes_count eraseblock_size total_eraseblocks reserved_for_bad; do [ -r "$d/$f" ] && { printf '%s=' "$f"; cat "$d/$f"; }; done; done
echo "READ-ONLY ONLY: private calibration partitions are not dumped or modified."
FLASH_EOF
chmod 0755 files/usr/sbin/xg040md-runtime-check.sh files/usr/sbin/xg040md-flash-info.sh
echo "XG-040G-MD diy-part2 completed."
