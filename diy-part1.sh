#!/usr/bin/env bash
# XG-040G-MD / AN7581: only fetch the NPU status UI; not the kernel NPU/PPE driver.
set -Eeuo pipefail
source "$GITHUB_WORKSPACE/upstream.lock"
readonly PKG_NAME="luci-app-airoha-npu"
readonly PKG_DIR="$PWD/package/custom/$PKG_NAME"
readonly PKG_REPO="$AIROHA_NPU_UI_REPO"
readonly PKG_COMMIT="$AIROHA_NPU_UI_COMMIT"
die() { echo "::error::$*" >&2; exit 1; }
[ -f include/toplevel.mk ] || die "Run from ImmortalWrt source root"

# Pin the generated APK distfeeds.list to the six supported Vsean feeds.
python3 "$GITHUB_WORKSPACE/scripts/patch-distfeeds-list.py" --source "$PWD"

# Patch only the pinned odhcpd revision used by this ImmortalWrt baseline.
bash "$GITHUB_WORKSPACE/scripts/prepare-odhcpd-dynamic-pd-pool.sh"

# Replace the stock LuCI AdGuard Home package with the pinned kenzok8 source.
bash "$GITHUB_WORKSPACE/scripts/replace-luci-app-adguardhome.sh"

# Avoid treating iptables-nft compatibility rules as legacy iptables rules in LuCI.
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-nftables-legacy-detection.py" --source "$PWD"
# Complete Simplified Chinese strings in the Dashboard temperature tab and history chart.
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-dashboard-temperature-zh.py" "$PWD/feeds/luci/modules/luci-mod-dashboard/po/zh_Hans/dashboard.po"
bash "$GITHUB_WORKSPACE/scripts/prepare-luci-app-pon-status.sh"

# NET_AIROHA_FLOW_STATS enables optional PPE flow counters; it is not the
# software/hardware flow-offload switch. Keep it disabled for the first PPE
# offload experiment so PPE initialization does not depend on NPU stats support.
readonly AIROHA_KERNEL_CONFIG="$PWD/target/linux/airoha/an7581/config-6.18"
[ -f "$AIROHA_KERNEL_CONFIG" ] || die "Missing AN7581 Linux kernel config fragment: $AIROHA_KERNEL_CONFIG"
flow_stats_entries="$(awk '/^(CONFIG_NET_AIROHA_FLOW_STATS=.*|# CONFIG_NET_AIROHA_FLOW_STATS is not set)$/ { n++ } END { print n+0 }' "$AIROHA_KERNEL_CONFIG")"
[ "$flow_stats_entries" -eq 1 ] || die "Expected exactly one NET_AIROHA_FLOW_STATS entry in $AIROHA_KERNEL_CONFIG; found $flow_stats_entries"
if grep -Fxq '# CONFIG_NET_AIROHA_FLOW_STATS is not set' "$AIROHA_KERNEL_CONFIG"; then
  echo "[OK] Optional NET_AIROHA_FLOW_STATS counters remain disabled"
else
  sed -i -E 's/^CONFIG_NET_AIROHA_FLOW_STATS=.*/# CONFIG_NET_AIROHA_FLOW_STATS is not set/' "$AIROHA_KERNEL_CONFIG"
  grep -Fxq '# CONFIG_NET_AIROHA_FLOW_STATS is not set' "$AIROHA_KERNEL_CONFIG" || die "Failed to disable optional NET_AIROHA_FLOW_STATS in $AIROHA_KERNEL_CONFIG"
  echo "[OK] Disabled optional NET_AIROHA_FLOW_STATS counters"
fi


# AN7581 cpufreq default: conservative; keep ondemand available for manual selection.
python3 - "$AIROHA_KERNEL_CONFIG" <<'PY'
from pathlib import Path
import re, sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
ondemand = re.compile(r"^(?:CONFIG_CPU_FREQ_DEFAULT_GOV_ONDEMAND=.*|# CONFIG_CPU_FREQ_DEFAULT_GOV_ONDEMAND is not set)$", re.M)
conservative = re.compile(r"^(?:CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=.*|# CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE is not set)$", re.M)
if len(ondemand.findall(text)) != 1:
    raise SystemExit("expected exactly one CPU_FREQ_DEFAULT_GOV_ONDEMAND selection")
text = ondemand.sub("# CONFIG_CPU_FREQ_DEFAULT_GOV_ONDEMAND is not set", text, count=1)
matches = conservative.findall(text)
if len(matches) > 1:
    raise SystemExit("duplicate CPU_FREQ_DEFAULT_GOV_CONSERVATIVE entries")
if matches:
    text = conservative.sub("CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y", text, count=1)
else:
    text = text.rstrip() + "\nCONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y\n"
if "CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y" not in text:
    raise SystemExit("failed to select conservative cpufreq default")
path.write_text(text, encoding="utf-8")
PY
echo "[OK] AN7581 cpufreq default set to conservative; ondemand remains available."

# Require the reviewed upstream RX-ring sizing backport.
# The official ImmortalWrt base carries commit e84b89f17a12; do not inject the
# later-withdrawn RX_NO_CPU_DSCP interrupt patch.
readonly AIROHA_PATCH_DIR="$PWD/target/linux/airoha/patches-6.18"
readonly AIROHA_RING_PATCH="$AIROHA_PATCH_DIR/182-v7.4-net-airoha-grow-the-small-RX-rings.patch"
[ -d "$AIROHA_PATCH_DIR" ] || die "Missing Airoha 6.18 kernel patch directory"
[ -f "$AIROHA_RING_PATCH" ] || die "Pinned upstream RX ring-size backport (patch 182) is missing; review upstream.lock before proceeding"
rm -f "$AIROHA_PATCH_DIR/181-v7.4-net-airoha-handle-RX_NO_CPU_DSCP-interrupt.patch"
grep -Fq 'From e84b89f17a12a7cfc526eb1c18ac02e8777e18c9 ' "$AIROHA_RING_PATCH" || die "Unexpected patch 182 revision; expected upstream commit e84b89f17a12"

# The official ImmortalWrt base carries generic AN7581 drivers. Vendor only
# the reviewed XG-040G-MD PON / PPE deltas from the pinned PON reference snapshot.
readonly AIROHA_LOCAL_PATCH_DIR="$GITHUB_WORKSPACE/patches/xg-040g-md"
readonly AIROHA_PON_PATCHES=(
  "202-28-pinctrl-airoha-an7581-split-pon-tx-disable-gpio.patch"
  "608-net-pcs-airoha-add-AN7581-PON-line-modes.patch"
  "922-net-airoha-add-AN7581-PON-data-and-control-paths.patch"
  "925-net-airoha-add-PON-PPE-offload-metadata.patch"
  "926-net-airoha-npu-bound-mailbox-wait.patch"
  "927-net-airoha-select-NBQ-for-PPE-egress-on-external-SerDes.patch"
  "928-net-airoha-expose-PPE-bind-rate-threshold.patch"
  "930-net-airoha-fix-native-l2b-entry-layout.patch"
  "980-revert-fraglist-gro-by-default.patch"
)
for name in "${AIROHA_PON_PATCHES[@]}"; do
  source_patch="$AIROHA_LOCAL_PATCH_DIR/$name"
  target_patch="$AIROHA_PATCH_DIR/$name"
  [ -s "$source_patch" ] || die "Required PON/EN7581 patch missing: $source_patch"
  if [ -e "$target_patch" ]; then
    cmp -s "$source_patch" "$target_patch" || die "Conflicting Airoha patch already exists: $target_patch"
  else
    cp "$source_patch" "$target_patch"
  fi
done

# Official ImmortalWrt already supplies the reviewed RX ring-size and LRO patches.
readonly AIROHA_LRO_PATCH="$AIROHA_PATCH_DIR/194-v7.2-net-airoha-add-LRO-offload-support.patch"
[ -f "$AIROHA_LRO_PATCH" ] || die "Required upstream Airoha LRO patch 194 is missing"
grep -Fq 'NETIF_F_LRO' "$AIROHA_LRO_PATCH" || die "Airoha LRO patch content mismatch"
grep -Fq 'From e84b89f17a12a7cfc526eb1c18ac02e8777e18c9 ' "$AIROHA_RING_PATCH" || die "Unexpected patch 182 revision"

# Preserve the official DTS baseline and add only the Nokia PON hardware wiring / NVMEM cells.
python3 "$GITHUB_WORKSPACE/scripts/patch-pon-dts.py" --source "$PWD"

# The official ImmortalWrt AN7581 board script omits the Nokia MD PON WAN mapping.
# Keep the four copper ports as LAN and expose pon0 as the netifd WAN device.
python3 "$GITHUB_WORKSPACE/scripts/patch-xg040md-network.py" --source "$PWD"

# Guard Nokia MD UBI upgrades against incomplete boot-chain / optical NVMEM layouts.
# Also enable UBI Fastmap and the U-Boot environment NVMEM provider used by the
# redundant ubootenv/ubootenv2 volumes in the board DTS.
python3 "$GITHUB_WORKSPACE/scripts/patch-xg040md-ubi-upgrade.py" --source "$PWD"

# Add the reviewed AN7581 PPE fixes from the pinned PON/PPE reference tree.
# Keep them in the device overlay and copy into the pinned Linux 6.18 series
# after the source checkout; patch numbering makes them follow native L2B 930.
readonly AIROHA_IPV6_PPPOE_PATCH="931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch"
readonly AIROHA_BRIDGE_PORT_PATCH="932-net-airoha-ppe-support-bridge-fdb-port-offload.patch"
for name in "$AIROHA_IPV6_PPPOE_PATCH" "$AIROHA_BRIDGE_PORT_PATCH"; do
  source_patch="$AIROHA_LOCAL_PATCH_DIR/$name"
  target_patch="$AIROHA_PATCH_DIR/$name"
  [ -f "$source_patch" ] || die "Reviewed local Airoha patch missing: $source_patch"
  if [ -e "$target_patch" ]; then
    cmp -s "$source_patch" "$target_patch" || die "Conflicting Airoha patch already exists: $target_patch"
  else
    cp "$source_patch" "$target_patch"
  fi
done
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' "$AIROHA_PATCH_DIR/$AIROHA_IPV6_PPPOE_PATCH" || die "IPv6 PPPoE session-ID preservation hunk missing"
grep -Fq 'PPE_PKT_TYPE_IPV6_ROUTE_3T' "$AIROHA_PATCH_DIR/$AIROHA_IPV6_PPPOE_PATCH" || die "AN7581 IPv6 stats exclusion hunk missing"
grep -Fq 'VLAN_ETH_HLEN + 16' "$AIROHA_PATCH_DIR/$AIROHA_IPV6_PPPOE_PATCH" || die "PPPoE/VLAN frame-size headroom hunk missing"
grep -Fq 'dev_fill_forward_path' "$AIROHA_PATCH_DIR/$AIROHA_BRIDGE_PORT_PATCH" || die "Lockless bridge-port resolution hunk missing"
grep -Fq 'dev_hold(slave_dev)' "$AIROHA_PATCH_DIR/$AIROHA_BRIDGE_PORT_PATCH" || die "Bridge slave device reference acquisition missing"
grep -Fq 'dev_put(slave_dev)' "$AIROHA_PATCH_DIR/$AIROHA_BRIDGE_PORT_PATCH" || die "Bridge slave device reference release missing"
! grep -Eq '^\+[[:space:]]*.*br_fdb_find_port' "$AIROHA_PATCH_DIR/$AIROHA_BRIDGE_PORT_PATCH" || die "Do not use RTNL-dependent br_fdb_find_port in flowtable offload workqueue"
echo "[OK] Added reviewed AN7581 IPv6-PPPoE and bridge-slave PPE flow-offload fixes."

# Add the EN7581 PSE shared-buffer fix for Port 7 (CDM4/TDMA).
# This is a narrow SoC-gated register update; it does not import Wi-Fi/WED
# configuration. Keep it after the existing PPE flow-offload fixes.
readonly AIROHA_TDMA_PSE_PATCH="933-net-airoha-enable-tdma-pse-shared-buffer.patch"
source_patch="$AIROHA_LOCAL_PATCH_DIR/$AIROHA_TDMA_PSE_PATCH"
target_patch="$AIROHA_PATCH_DIR/$AIROHA_TDMA_PSE_PATCH"
[ -f "$source_patch" ] || die "Reviewed EN7581 TDMA PSE patch missing: $source_patch"
if [ -e "$target_patch" ]; then
  cmp -s "$source_patch" "$target_patch" || die "Conflicting EN7581 TDMA PSE patch already exists: $target_patch"
else
  cp "$source_patch" "$target_patch"
fi
grep -Fq 'REG_FE_PSE_FC_CFG' "$target_patch" || die "PSE flow-control register definition missing"
grep -Fq 'PSE_FC_TDMA_SHARE_DIS_MASK' "$target_patch" || die "TDMA shared-buffer disable bit definition missing"
grep -Fq 'airoha_is_7581(eth)' "$target_patch" || die "PSE shared-buffer update must be gated to EN7581"
grep -Fq 'airoha_fe_clear(eth, REG_FE_PSE_FC_CFG' "$target_patch" || die "PSE TDMA shared-buffer clear operation missing"
echo "[OK] Added EN7581 PSE Port 7 / CDM4 TDMA shared-buffer fix."

# Sync narrowly scoped AN7581 fixes from wuziwei/ponwrt-ZN504-HG5585F.
# The pinned official 310-10 patch already disconnects phylink and uses
# port->lock for MIB stats. The old 310-11/310-12 contexts are already
# consumed by 310-10, so those duplicate patches must not be staged.
readonly AIROHA_REFERENCE_SYNC_PATCHES=(
  "941-01-net-airoha-npu-expose-cached-firmware-info.patch"
  "941-02-net-airoha-decode-ipv6-smac-metadata.patch"
  "947-net-airoha-initialize-lan-sram-congestion.patch"
  "947-net-airoha-initialize-wan-sram-congestion.patch"
  "951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch"
  "951-02-net-airoha-preserve-bridge-ttl.patch"
  "995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch"
)
[ -s "$AIROHA_PATCH_DIR/310-10-net-airoha-add-phylink-support.patch" ] || die "Required AN7581 phylink foundation patch 310-10 is missing"
grep -Fq 'phylink_disconnect_phy(dev->phylink);' "$AIROHA_PATCH_DIR/310-10-net-airoha-add-phylink-support.patch" || die "Official 310-10 no longer disconnects phylink during device stop"
grep -Fq 'spin_lock(&port->lock);' "$AIROHA_PATCH_DIR/310-10-net-airoha-add-phylink-support.patch" || die "Official 310-10 no longer provides the shared MIB port lock"
grep -Fq 'spin_unlock(&port->lock);' "$AIROHA_PATCH_DIR/310-10-net-airoha-add-phylink-support.patch" || die "Official 310-10 shared MIB port lock unlock missing"
for name in "${AIROHA_REFERENCE_SYNC_PATCHES[@]}"; do
  source_patch="$AIROHA_LOCAL_PATCH_DIR/$name"
  target_patch="$AIROHA_PATCH_DIR/$name"
  [ -s "$source_patch" ] || die "Reviewed upstream Airoha patch missing: $source_patch"
  if [ -e "$target_patch" ]; then
    cmp -s "$source_patch" "$target_patch" || die "Conflicting upstream Airoha patch already exists: $target_patch"
  else
    cp "$source_patch" "$target_patch"
  fi
done
# 941-02 decodes metadata fields defined by the earlier IPv6 PPPoE patch 931.
grep -Fq 'AIROHA_FOE_MAC_SMAC_ID' "$AIROHA_PATCH_DIR/941-02-net-airoha-decode-ipv6-smac-metadata.patch" || die "IPv6 SMAC selector decoder missing"
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' "$AIROHA_PATCH_DIR/941-02-net-airoha-decode-ipv6-smac-metadata.patch" || die "IPv6 PPPoE SID decoder missing"
grep -Fq 'airoha_qdma_init_lan_sram_congestion' "$AIROHA_PATCH_DIR/947-net-airoha-initialize-lan-sram-congestion.patch" || die "AN7581 LAN SRAM congestion helper missing"
grep -Fq 'airoha_qdma_init_wan_sram_congestion' "$AIROHA_PATCH_DIR/947-net-airoha-initialize-wan-sram-congestion.patch" || die "AN7581 WAN SRAM congestion helper missing"
grep -Fq 'NFPROTO_BRIDGE' "$AIROHA_PATCH_DIR/951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch" || die "Bridge fastpath hop-limit guard missing"
grep -Fq 'rule->is_bridge' "$AIROHA_PATCH_DIR/951-02-net-airoha-preserve-bridge-ttl.patch" || die "PPE bridge TTL guard missing"
grep -Fq 'dma_wmb();' "$AIROHA_PATCH_DIR/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch" || die "NPU mailbox DMA write barrier missing"
grep -Fq 'dma_rmb();' "$AIROHA_PATCH_DIR/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch" || die "NPU mailbox DMA read barrier missing"
echo "[OK] Added selected AN7581 phylink, QDMA SRAM, NPU metadata, bridge TTL and mailbox ordering fixes."

# Add the SkyHigh SPI-NAND robust-read workaround.
# Linux 6.18 already has the SkyHigh device driver; this patch only improves
# post-read READY confirmation for manufacturer ID 0x01. Other NAND vendors
# retain the normal upstream spinand_wait() path.
readonly SKYHIGH_PATCH_NAME="600-mtd-spinand-add-skyhigh-robust-read-workaround.patch"
readonly SKYHIGH_PATCH_SOURCE="$AIROHA_LOCAL_PATCH_DIR/$SKYHIGH_PATCH_NAME"
readonly SKYHIGH_PATCH_DIR="$PWD/target/linux/generic/pending-6.18"
[ -d "$SKYHIGH_PATCH_DIR" ] || die "Missing Linux 6.18 generic pending patch directory: $SKYHIGH_PATCH_DIR"
[ -s "$SKYHIGH_PATCH_SOURCE" ] || die "SkyHigh SPI-NAND workaround patch is missing: $SKYHIGH_PATCH_SOURCE"
readonly SKYHIGH_PATCH_TARGET="$SKYHIGH_PATCH_DIR/$SKYHIGH_PATCH_NAME"
if [ -e "$SKYHIGH_PATCH_TARGET" ]; then
  cmp -s "$SKYHIGH_PATCH_SOURCE" "$SKYHIGH_PATCH_TARGET" || die "Conflicting SkyHigh SPI-NAND patch already exists: $SKYHIGH_PATCH_TARGET"
else
  cp "$SKYHIGH_PATCH_SOURCE" "$SKYHIGH_PATCH_TARGET"
fi
grep -Fq 'spinand_read_page_wait' "$SKYHIGH_PATCH_TARGET" || die "SkyHigh READY polling helper missing"
grep -Fq 'spinand->id.data[0] == 0x01' "$SKYHIGH_PATCH_TARGET" || die "SkyHigh manufacturer-ID guard missing"
grep -Fq 'msecs_to_jiffies(400)' "$SKYHIGH_PATCH_TARGET" || die "SkyHigh bounded read timeout missing"
grep -Fq 'spinand_mtd_continuous_page_r' "$SKYHIGH_PATCH_TARGET" || die "SkyHigh continuous-read path workaround missing"
echo "[OK] Added SkyHigh SPI-NAND robust-read workaround to generic Linux 6.18 patch series."




[[ "$PKG_COMMIT" =~ ^[0-9a-f]{40}$ ]] || die "Invalid NPU UI commit pin"
mkdir -p "$(dirname "$PKG_DIR")"
rm -rf "$PKG_DIR"
git clone --no-checkout --filter=blob:none "$PKG_REPO" "$PKG_DIR"
git -C "$PKG_DIR" fetch --depth=1 origin "$PKG_COMMIT"
git -C "$PKG_DIR" checkout --detach FETCH_HEAD
python3 "$GITHUB_WORKSPACE/scripts/patch-airoha-npu-dashboard.py" --mode stable --package "$PKG_DIR"
[ -f "$PKG_DIR/Makefile" ] || die "$PKG_NAME Makefile missing"
grep -q 'LUCI_TITLE' "$PKG_DIR/Makefile" || die "Not a LuCI package"


# Pin and vendor the per-client HQoS LuCI application.
# Preserve upstream LuCI/RPC/UCI and CPU/IFB fallback, plus an independent
# standard-TC Airoha HTB/ETS candidate. Hardware use is gated by live driver,
# QDMA allocation, hardware classifier acceptance and per-direction validation.
readonly HQOS_SOURCE_DIR="$PWD/tmp/hqos-luci-source"
readonly HQOS_DEST="$PWD/package/custom/luci-app-hqos"
[[ "$HQOS_COMMIT" =~ ^[0-9a-f]{40}$ ]] || die "Invalid HQoS source commit pin"
[[ "$HQOS_BRANCH" == "openwrt-25.12" ]] || die "HQoS source must use upstream openwrt-25.12 branch"
rm -rf "$HQOS_SOURCE_DIR" "$HQOS_DEST"
git clone --filter=blob:none --no-checkout --depth=1 "$HQOS_REPO" "$HQOS_SOURCE_DIR"
git -C "$HQOS_SOURCE_DIR" fetch --depth=1 origin "$HQOS_COMMIT"
git -C "$HQOS_SOURCE_DIR" sparse-checkout init --cone
git -C "$HQOS_SOURCE_DIR" sparse-checkout set applications/luci-app-hqos
git -C "$HQOS_SOURCE_DIR" checkout --detach FETCH_HEAD
[[ "$(git -C "$HQOS_SOURCE_DIR" rev-parse HEAD)" == "$HQOS_COMMIT" ]] || die "HQoS checkout does not match the locked commit"
echo "[INFO] HQoS source: $HQOS_REPO / $HQOS_BRANCH / $HQOS_COMMIT"
cp -a "$HQOS_SOURCE_DIR/applications/luci-app-hqos" "$HQOS_DEST"
python3 "$GITHUB_WORKSPACE/scripts/patch-hqos-package.py" --package "$HQOS_DEST"
[ -f "$HQOS_DEST/Makefile" ] || die "HQoS LuCI package was not staged"

bash "$GITHUB_WORKSPACE/scripts/prepare-rtp2httpd.sh"

# Register package/custom as a local feed; otherwise Kconfig cannot see the package.
CUSTOM_FEED_LINE="src-link custom $PWD/package/custom"
if grep -qE '^src-link[[:space:]]+custom[[:space:]]+' feeds.conf.default; then
  grep -qxF "$CUSTOM_FEED_LINE" feeds.conf.default || die "A different custom feed path is already configured"
else
  printf '%s\n' "$CUSTOM_FEED_LINE" >> feeds.conf.default
fi

./scripts/feeds update custom

# Install the custom NPU UI and PON status packages.
# UBNM is intentionally excluded from this firmware profile; do not stage or
# require either its backend or LuCI frontend.
./scripts/feeds install -f -p custom "$PKG_NAME"
./scripts/feeds install -f -p custom luci-app-pon-status
./scripts/feeds install -f -p custom luci-app-hqos

./scripts/feeds install -p custom rtp2httpd
./scripts/feeds install -p custom luci-app-rtp2httpd

# Fix two upstream Kconfig dependency loops before prepare-tmpinfo/defconfig.
python3 "$GITHUB_WORKSPACE/scripts/fix-kconfig-recursive-deps.py" --source "$PWD"

# Register the repository-owned PPPoE Relay LuCI package as a dedicated local feed.
# This makes package metadata indexing point directly at the version-controlled source.
readonly PPP_RELAY_LOCAL="$GITHUB_WORKSPACE/package/local/luci-app-pppoe-relay"
readonly PPP_RELAY_FEED_LINE="src-link local $GITHUB_WORKSPACE/package/local"
[ -f "$PPP_RELAY_LOCAL/Makefile" ] || die "Local luci-app-pppoe-relay source is missing"
[ -f "$PWD/feeds/packages/net/rp-pppoe/Makefile" ] || die "rp-pppoe daemon package source is missing"
grep -Fq 'files/pppoe-relay.init $(1)/etc/init.d/pppoe-relay' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay no longer owns the expected init script"
grep -Fq 'define Package/rp-pppoe-common' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-common package definition is missing"
grep -Eq '^[[:space:]]+DEPENDS:=ppp || die "rp-pppoe-common no longer declares its ppp dependency"
grep -Fq 'define Package/rp-pppoe-relay' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay package definition is missing"
grep -Eq '^[[:space:]]+DEPENDS:=\+rp-pppoe-common || die "rp-pppoe-relay no longer declares rp-pppoe-common dependency"
[ -s "$PPP_RELAY_LOCAL/po/zh_Hans/pppoe-relay.po" ] || die "Local PPPoE Relay Simplified Chinese translation source is missing"
readonly PPP_RELAY_INIT="$PWD/feeds/packages/net/rp-pppoe/files/pppoe-relay.init"
[ -f "$PPP_RELAY_INIT" ] || die "rp-pppoe-relay init script is missing"
python3 - "$PPP_RELAY_INIT" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
old = '[ -z "${NEED_INTFS}" ] || return 1 # need at least 2 interfaces, one for server(s) and one for client(s)'
new = '''if [ -n "${NEED_INTFS}" ]; then
		logger -t pppoe-relay "Not started: unable to resolve required netifd interfaces (missing=${NEED_INTFS}; server=${server_interfaces}; client=${client_interfaces})"
		return 1
	fi'''
marker = 'unable to resolve required netifd interfaces'
if marker not in text:
    if old not in text:
        raise SystemExit("unexpected rp-pppoe-relay init script; missing interface validation anchor")
    text = text.replace(old, new, 1)
path.write_text(text, encoding="utf-8")
if marker not in path.read_text(encoding="utf-8"):
    raise SystemExit("failed to add PPPoE Relay interface-resolution diagnostic")
PY
grep -Fq 'unable to resolve required netifd interfaces' "$PPP_RELAY_INIT" || die "PPPoE Relay interface diagnostic patch failed"
if grep -qE '^src-link[[:space:]]+local[[:space:]]+' feeds.conf.default; then
  grep -qxF "$PPP_RELAY_FEED_LINE" feeds.conf.default || die "A different local feed path is already configured"
else
  printf '%s\n' "$PPP_RELAY_FEED_LINE" >> feeds.conf.default
fi
./scripts/feeds update local
# Do not use "scripts/feeds install" here: its preferred-feed lookup can fall
# back to the upstream luci source package when the local index does not expose
# this package as a distinct source. Link the repository-owned package directly.
rm -rf "$PWD/package/feeds/luci/luci-app-pppoe-relay"
mkdir -p "$PWD/package/feeds/local"
rm -f "$PWD/package/feeds/local/luci-app-pppoe-relay"
ln -s "$PPP_RELAY_LOCAL" "$PWD/package/feeds/local/luci-app-pppoe-relay"
[ -L "$PWD/package/feeds/local/luci-app-pppoe-relay" ] || die "Local PPPoE Relay package symlink is missing"
[ -f "$PWD/package/feeds/local/luci-app-pppoe-relay/Makefile" ] || die "Local PPPoE Relay package Makefile is not reachable"
[ "$(readlink -f "$PWD/package/feeds/local/luci-app-pppoe-relay")" = "$(readlink -f "$PPP_RELAY_LOCAL")" ] || die "Local PPPoE Relay feed link does not resolve to the repository-owned source"
[ ! -e "$PWD/package/feeds/luci/luci-app-pppoe-relay" ] || die "Upstream LuCI PPPoE Relay package is still active alongside the local override"
[ ! -e "$PWD/package/feeds/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay" ] || die "Local LuCI package still contains the conflicting init script"
echo "[OK] Local PPPoE Relay package linked directly; rp-pppoe-relay remains the sole owner of /etc/init.d/pppoe-relay"

bash "$GITHUB_WORKSPACE/scripts/prepare-zerotier.sh"
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-base-zh.py" "$PWD/feeds/luci"

rm -f tmp/.packageinfo tmp/.targetinfo
rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
rm -f tmp/.config-package.in tmp/.config-target.in
make -s prepare-tmpinfo OPENWRT_BUILD=
[ -s tmp/.packageinfo ] || die "tmp/.packageinfo missing"
for p in kmod-airoha-xpon kmod-airoha-pon-frontend kmod-airoha-en7572 airoha-pond airoha-ponctl airoha-pon-debug luci-app-pon luci-app-iptv \
  luci-app-pon-status \
  "$PKG_NAME" luci-app-hqos rtp2httpd luci-app-rtp2httpd luci-i18n-rtp2httpd-zh-cn \
  luci-i18n-airoha-npu-zh-cn \
  luci-app-pppoe-relay luci-i18n-pppoe-relay-zh-cn \
  luci-compat rp-pppoe-common rp-pppoe-relay ppp \
  openssh-sftp-server; do
  grep -qx "Package: $p" tmp/.packageinfo || { grep -n -A8 -B2 "$p" tmp/.packageinfo || true; die "$p not indexed"; }
done
# The local LuCI package must be the sole indexed provider, and every declared
# runtime dependency must exist in the package metadata generated from active feeds.
relay_count="$(grep -Fxc "Package: luci-app-pppoe-relay" tmp/.packageinfo || true)"
[ "$relay_count" -eq 1 ] || die "Expected exactly one luci-app-pppoe-relay package record, found $relay_count"
for p in luci-compat rp-pppoe-common rp-pppoe-relay ppp; do
  grep -qx "Package: $p" tmp/.packageinfo || die "PPPoE Relay runtime dependency is missing from package index: $p"
done
echo "[OK] Local PPPoE Relay override and complete runtime dependency chain are indexed."
echo "[OK] $PKG_NAME package metadata available; proxy repositories not cloned."
 "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-common no longer declares its ppp dependency"
grep -Fq 'define Package/rp-pppoe-relay' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay package definition is missing"
grep -Fq 'DEPENDS:=+rp-pppoe-common' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay no longer declares rp-pppoe-common dependency"
[ -s "$PPP_RELAY_LOCAL/po/zh_Hans/pppoe-relay.po" ] || die "Local PPPoE Relay Simplified Chinese translation source is missing"
readonly PPP_RELAY_INIT="$PWD/feeds/packages/net/rp-pppoe/files/pppoe-relay.init"
[ -f "$PPP_RELAY_INIT" ] || die "rp-pppoe-relay init script is missing"
python3 - "$PPP_RELAY_INIT" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
old = '[ -z "${NEED_INTFS}" ] || return 1 # need at least 2 interfaces, one for server(s) and one for client(s)'
new = '''if [ -n "${NEED_INTFS}" ]; then
		logger -t pppoe-relay "Not started: unable to resolve required netifd interfaces (missing=${NEED_INTFS}; server=${server_interfaces}; client=${client_interfaces})"
		return 1
	fi'''
marker = 'unable to resolve required netifd interfaces'
if marker not in text:
    if old not in text:
        raise SystemExit("unexpected rp-pppoe-relay init script; missing interface validation anchor")
    text = text.replace(old, new, 1)
path.write_text(text, encoding="utf-8")
if marker not in path.read_text(encoding="utf-8"):
    raise SystemExit("failed to add PPPoE Relay interface-resolution diagnostic")
PY
grep -Fq 'unable to resolve required netifd interfaces' "$PPP_RELAY_INIT" || die "PPPoE Relay interface diagnostic patch failed"
if grep -qE '^src-link[[:space:]]+local[[:space:]]+' feeds.conf.default; then
  grep -qxF "$PPP_RELAY_FEED_LINE" feeds.conf.default || die "A different local feed path is already configured"
else
  printf '%s\n' "$PPP_RELAY_FEED_LINE" >> feeds.conf.default
fi
./scripts/feeds update local
# Do not use "scripts/feeds install" here: its preferred-feed lookup can fall
# back to the upstream luci source package when the local index does not expose
# this package as a distinct source. Link the repository-owned package directly.
rm -rf "$PWD/package/feeds/luci/luci-app-pppoe-relay"
mkdir -p "$PWD/package/feeds/local"
rm -f "$PWD/package/feeds/local/luci-app-pppoe-relay"
ln -s "$PPP_RELAY_LOCAL" "$PWD/package/feeds/local/luci-app-pppoe-relay"
[ -L "$PWD/package/feeds/local/luci-app-pppoe-relay" ] || die "Local PPPoE Relay package symlink is missing"
[ -f "$PWD/package/feeds/local/luci-app-pppoe-relay/Makefile" ] || die "Local PPPoE Relay package Makefile is not reachable"
[ "$(readlink -f "$PWD/package/feeds/local/luci-app-pppoe-relay")" = "$(readlink -f "$PPP_RELAY_LOCAL")" ] || die "Local PPPoE Relay feed link does not resolve to the repository-owned source"
[ ! -e "$PWD/package/feeds/luci/luci-app-pppoe-relay" ] || die "Upstream LuCI PPPoE Relay package is still active alongside the local override"
[ ! -e "$PWD/package/feeds/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay" ] || die "Local LuCI package still contains the conflicting init script"
echo "[OK] Local PPPoE Relay package linked directly; rp-pppoe-relay remains the sole owner of /etc/init.d/pppoe-relay"

bash "$GITHUB_WORKSPACE/scripts/prepare-zerotier.sh"
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-base-zh.py" "$PWD/feeds/luci"

rm -f tmp/.packageinfo tmp/.targetinfo
rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
rm -f tmp/.config-package.in tmp/.config-target.in
make -s prepare-tmpinfo OPENWRT_BUILD=
[ -s tmp/.packageinfo ] || die "tmp/.packageinfo missing"
for p in kmod-airoha-xpon kmod-airoha-pon-frontend kmod-airoha-en7572 airoha-pond airoha-ponctl airoha-pon-debug luci-app-pon luci-app-iptv \
  luci-app-pon-status \
  "$PKG_NAME" luci-app-hqos rtp2httpd luci-app-rtp2httpd luci-i18n-rtp2httpd-zh-cn \
  luci-i18n-airoha-npu-zh-cn \
  luci-app-pppoe-relay luci-i18n-pppoe-relay-zh-cn \
  luci-compat rp-pppoe-common rp-pppoe-relay ppp \
  openssh-sftp-server; do
  grep -qx "Package: $p" tmp/.packageinfo || { grep -n -A8 -B2 "$p" tmp/.packageinfo || true; die "$p not indexed"; }
done
# The local LuCI package must be the sole indexed provider, and every declared
# runtime dependency must exist in the package metadata generated from active feeds.
relay_count="$(grep -Fxc "Package: luci-app-pppoe-relay" tmp/.packageinfo || true)"
[ "$relay_count" -eq 1 ] || die "Expected exactly one luci-app-pppoe-relay package record, found $relay_count"
for p in luci-compat rp-pppoe-common rp-pppoe-relay ppp; do
  grep -qx "Package: $p" tmp/.packageinfo || die "PPPoE Relay runtime dependency is missing from package index: $p"
done
echo "[OK] Local PPPoE Relay override and complete runtime dependency chain are indexed."
echo "[OK] $PKG_NAME package metadata available; proxy repositories not cloned."
 "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay no longer declares rp-pppoe-common dependency"
[ -s "$PPP_RELAY_LOCAL/po/zh_Hans/pppoe-relay.po" ] || die "Local PPPoE Relay Simplified Chinese translation source is missing"
readonly PPP_RELAY_INIT="$PWD/feeds/packages/net/rp-pppoe/files/pppoe-relay.init"
[ -f "$PPP_RELAY_INIT" ] || die "rp-pppoe-relay init script is missing"
python3 - "$PPP_RELAY_INIT" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
old = '[ -z "${NEED_INTFS}" ] || return 1 # need at least 2 interfaces, one for server(s) and one for client(s)'
new = '''if [ -n "${NEED_INTFS}" ]; then
		logger -t pppoe-relay "Not started: unable to resolve required netifd interfaces (missing=${NEED_INTFS}; server=${server_interfaces}; client=${client_interfaces})"
		return 1
	fi'''
marker = 'unable to resolve required netifd interfaces'
if marker not in text:
    if old not in text:
        raise SystemExit("unexpected rp-pppoe-relay init script; missing interface validation anchor")
    text = text.replace(old, new, 1)
path.write_text(text, encoding="utf-8")
if marker not in path.read_text(encoding="utf-8"):
    raise SystemExit("failed to add PPPoE Relay interface-resolution diagnostic")
PY
grep -Fq 'unable to resolve required netifd interfaces' "$PPP_RELAY_INIT" || die "PPPoE Relay interface diagnostic patch failed"
if grep -qE '^src-link[[:space:]]+local[[:space:]]+' feeds.conf.default; then
  grep -qxF "$PPP_RELAY_FEED_LINE" feeds.conf.default || die "A different local feed path is already configured"
else
  printf '%s\n' "$PPP_RELAY_FEED_LINE" >> feeds.conf.default
fi
./scripts/feeds update local
# Do not use "scripts/feeds install" here: its preferred-feed lookup can fall
# back to the upstream luci source package when the local index does not expose
# this package as a distinct source. Link the repository-owned package directly.
rm -rf "$PWD/package/feeds/luci/luci-app-pppoe-relay"
mkdir -p "$PWD/package/feeds/local"
rm -f "$PWD/package/feeds/local/luci-app-pppoe-relay"
ln -s "$PPP_RELAY_LOCAL" "$PWD/package/feeds/local/luci-app-pppoe-relay"
[ -L "$PWD/package/feeds/local/luci-app-pppoe-relay" ] || die "Local PPPoE Relay package symlink is missing"
[ -f "$PWD/package/feeds/local/luci-app-pppoe-relay/Makefile" ] || die "Local PPPoE Relay package Makefile is not reachable"
[ "$(readlink -f "$PWD/package/feeds/local/luci-app-pppoe-relay")" = "$(readlink -f "$PPP_RELAY_LOCAL")" ] || die "Local PPPoE Relay feed link does not resolve to the repository-owned source"
[ ! -e "$PWD/package/feeds/luci/luci-app-pppoe-relay" ] || die "Upstream LuCI PPPoE Relay package is still active alongside the local override"
[ ! -e "$PWD/package/feeds/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay" ] || die "Local LuCI package still contains the conflicting init script"
echo "[OK] Local PPPoE Relay package linked directly; rp-pppoe-relay remains the sole owner of /etc/init.d/pppoe-relay"

bash "$GITHUB_WORKSPACE/scripts/prepare-zerotier.sh"
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-base-zh.py" "$PWD/feeds/luci"

rm -f tmp/.packageinfo tmp/.targetinfo
rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
rm -f tmp/.config-package.in tmp/.config-target.in
make -s prepare-tmpinfo OPENWRT_BUILD=
[ -s tmp/.packageinfo ] || die "tmp/.packageinfo missing"
for p in kmod-airoha-xpon kmod-airoha-pon-frontend kmod-airoha-en7572 airoha-pond airoha-ponctl airoha-pon-debug luci-app-pon luci-app-iptv \
  luci-app-pon-status \
  "$PKG_NAME" luci-app-hqos rtp2httpd luci-app-rtp2httpd luci-i18n-rtp2httpd-zh-cn \
  luci-i18n-airoha-npu-zh-cn \
  luci-app-pppoe-relay luci-i18n-pppoe-relay-zh-cn \
  luci-compat rp-pppoe-common rp-pppoe-relay ppp \
  openssh-sftp-server; do
  grep -qx "Package: $p" tmp/.packageinfo || { grep -n -A8 -B2 "$p" tmp/.packageinfo || true; die "$p not indexed"; }
done
# The local LuCI package must be the sole indexed provider, and every declared
# runtime dependency must exist in the package metadata generated from active feeds.
relay_count="$(grep -Fxc "Package: luci-app-pppoe-relay" tmp/.packageinfo || true)"
[ "$relay_count" -eq 1 ] || die "Expected exactly one luci-app-pppoe-relay package record, found $relay_count"
for p in luci-compat rp-pppoe-common rp-pppoe-relay ppp; do
  grep -qx "Package: $p" tmp/.packageinfo || die "PPPoE Relay runtime dependency is missing from package index: $p"
done
echo "[OK] Local PPPoE Relay override and complete runtime dependency chain are indexed."
echo "[OK] $PKG_NAME package metadata available; proxy repositories not cloned."
 "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-common no longer declares its ppp dependency"
grep -Fq 'define Package/rp-pppoe-relay' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay package definition is missing"
grep -Fq 'DEPENDS:=+rp-pppoe-common' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay no longer declares rp-pppoe-common dependency"
[ -s "$PPP_RELAY_LOCAL/po/zh_Hans/pppoe-relay.po" ] || die "Local PPPoE Relay Simplified Chinese translation source is missing"
readonly PPP_RELAY_INIT="$PWD/feeds/packages/net/rp-pppoe/files/pppoe-relay.init"
[ -f "$PPP_RELAY_INIT" ] || die "rp-pppoe-relay init script is missing"
python3 - "$PPP_RELAY_INIT" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
old = '[ -z "${NEED_INTFS}" ] || return 1 # need at least 2 interfaces, one for server(s) and one for client(s)'
new = '''if [ -n "${NEED_INTFS}" ]; then
		logger -t pppoe-relay "Not started: unable to resolve required netifd interfaces (missing=${NEED_INTFS}; server=${server_interfaces}; client=${client_interfaces})"
		return 1
	fi'''
marker = 'unable to resolve required netifd interfaces'
if marker not in text:
    if old not in text:
        raise SystemExit("unexpected rp-pppoe-relay init script; missing interface validation anchor")
    text = text.replace(old, new, 1)
path.write_text(text, encoding="utf-8")
if marker not in path.read_text(encoding="utf-8"):
    raise SystemExit("failed to add PPPoE Relay interface-resolution diagnostic")
PY
grep -Fq 'unable to resolve required netifd interfaces' "$PPP_RELAY_INIT" || die "PPPoE Relay interface diagnostic patch failed"
if grep -qE '^src-link[[:space:]]+local[[:space:]]+' feeds.conf.default; then
  grep -qxF "$PPP_RELAY_FEED_LINE" feeds.conf.default || die "A different local feed path is already configured"
else
  printf '%s\n' "$PPP_RELAY_FEED_LINE" >> feeds.conf.default
fi
./scripts/feeds update local
# Do not use "scripts/feeds install" here: its preferred-feed lookup can fall
# back to the upstream luci source package when the local index does not expose
# this package as a distinct source. Link the repository-owned package directly.
rm -rf "$PWD/package/feeds/luci/luci-app-pppoe-relay"
mkdir -p "$PWD/package/feeds/local"
rm -f "$PWD/package/feeds/local/luci-app-pppoe-relay"
ln -s "$PPP_RELAY_LOCAL" "$PWD/package/feeds/local/luci-app-pppoe-relay"
[ -L "$PWD/package/feeds/local/luci-app-pppoe-relay" ] || die "Local PPPoE Relay package symlink is missing"
[ -f "$PWD/package/feeds/local/luci-app-pppoe-relay/Makefile" ] || die "Local PPPoE Relay package Makefile is not reachable"
[ "$(readlink -f "$PWD/package/feeds/local/luci-app-pppoe-relay")" = "$(readlink -f "$PPP_RELAY_LOCAL")" ] || die "Local PPPoE Relay feed link does not resolve to the repository-owned source"
[ ! -e "$PWD/package/feeds/luci/luci-app-pppoe-relay" ] || die "Upstream LuCI PPPoE Relay package is still active alongside the local override"
[ ! -e "$PWD/package/feeds/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay" ] || die "Local LuCI package still contains the conflicting init script"
echo "[OK] Local PPPoE Relay package linked directly; rp-pppoe-relay remains the sole owner of /etc/init.d/pppoe-relay"

bash "$GITHUB_WORKSPACE/scripts/prepare-zerotier.sh"
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-base-zh.py" "$PWD/feeds/luci"

rm -f tmp/.packageinfo tmp/.targetinfo
rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
rm -f tmp/.config-package.in tmp/.config-target.in
make -s prepare-tmpinfo OPENWRT_BUILD=
[ -s tmp/.packageinfo ] || die "tmp/.packageinfo missing"
for p in kmod-airoha-xpon kmod-airoha-pon-frontend kmod-airoha-en7572 airoha-pond airoha-ponctl airoha-pon-debug luci-app-pon luci-app-iptv \
  luci-app-pon-status \
  "$PKG_NAME" luci-app-hqos rtp2httpd luci-app-rtp2httpd luci-i18n-rtp2httpd-zh-cn \
  luci-i18n-airoha-npu-zh-cn \
  luci-app-pppoe-relay luci-i18n-pppoe-relay-zh-cn \
  luci-compat rp-pppoe-common rp-pppoe-relay ppp \
  openssh-sftp-server; do
  grep -qx "Package: $p" tmp/.packageinfo || { grep -n -A8 -B2 "$p" tmp/.packageinfo || true; die "$p not indexed"; }
done
# The local LuCI package must be the sole indexed provider, and every declared
# runtime dependency must exist in the package metadata generated from active feeds.
relay_count="$(grep -Fxc "Package: luci-app-pppoe-relay" tmp/.packageinfo || true)"
[ "$relay_count" -eq 1 ] || die "Expected exactly one luci-app-pppoe-relay package record, found $relay_count"
for p in luci-compat rp-pppoe-common rp-pppoe-relay ppp; do
  grep -qx "Package: $p" tmp/.packageinfo || die "PPPoE Relay runtime dependency is missing from package index: $p"
done
echo "[OK] Local PPPoE Relay override and complete runtime dependency chain are indexed."
echo "[OK] $PKG_NAME package metadata available; proxy repositories not cloned."
