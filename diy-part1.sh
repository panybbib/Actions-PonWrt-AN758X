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

# AN7581 ARM64 acceleration and watchdog max-timeout sysfs support.
python3 - "$AIROHA_KERNEL_CONFIG" <<'PY'
from pathlib import Path
import re
import sys
path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
required = (
    "CONFIG_CRYPTO_AES_ARM64=y",
    "CONFIG_CRYPTO_AES_ARM64_BS=y",
    "CONFIG_CRYPTO_AES_ARM64_NEON_BLK=y",
    "CONFIG_WATCHDOG_SYSFS=y",
)
for line in required:
    symbol = line.split("=", 1)[0]
    pattern = re.compile(
        rf"^(?:{re.escape(symbol)}=.*|# {re.escape(symbol)} is not set)$",
        re.MULTILINE,
    )
    matches = list(pattern.finditer(text))
    if len(matches) > 1:
        raise SystemExit(f"duplicate {symbol} entries in {path}")
    if matches:
        text = pattern.sub(line, text, count=1)
    else:
        text = text.rstrip() + "\n" + line + "\n"
path.write_text(text, encoding="utf-8")
for line in required:
    if line not in path.read_text(encoding="utf-8").splitlines():
        raise SystemExit(f"failed to select {line}")
print("[OK] AN7581 AES/NEON acceleration and watchdog sysfs enabled.")
PY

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
# Reject malformed local unified diffs before copying them into the kernel patch series.
python3 "$GITHUB_WORKSPACE/scripts/check-unified-diff-patches.py" "$AIROHA_LOCAL_PATCH_DIR"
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

# Ensure AN7581 uses the in-tree ARM64 AES/NEON implementations and watchdog sysfs.
python3 - "$PWD/target/linux/airoha/an7581/config-6.18" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
if not path.is_file():
    raise SystemExit(f"AN7581 Linux 6.18 config fragment missing: {path}")
text = path.read_text(encoding="utf-8")
required = (
    "CONFIG_CRYPTO_AES_ARM64=y",
    "CONFIG_CRYPTO_AES_ARM64_BS=y",
    "CONFIG_CRYPTO_AES_ARM64_NEON_BLK=y",
    "CONFIG_WATCHDOG_SYSFS=y",
    "CONFIG_REGULATOR_USERSPACE_CONSUMER=y",
)
lines = text.splitlines()
for entry in required:
    key = entry.split("=", 1)[0]
    lines = [line for line in lines if not line.startswith(key + "=") and line != f"# {key} is not set"]
    lines.append(entry)
path.write_text("\n".join(lines) + "\n", encoding="utf-8")
print("[OK] AN7581 ARM64 AES/NEON, watchdog sysfs and regulator userspace config enabled.")
PY

# Vendor firewall4 flowtable hardening into the pinned source.
readonly FW4_PATCH_SOURCE="$GITHUB_WORKSPACE/patches/firewall4"
readonly FW4_PATCH_TARGET="$PWD/package/network/config/firewall4/patches"
mkdir -p "$FW4_PATCH_TARGET"
for name in "003-firewall4-exclude-tun-from-flowtable.patch" "004-firewall4-bridge-flowtable-wifi-offload-and-control-bypass.patch" "005-firewall4-harden-hw-offload-device-filtering.patch" "006-firewall4-flowtable-macvlan-lowers.patch"; do
  source_patch="$FW4_PATCH_SOURCE/$name"
  target_patch="$FW4_PATCH_TARGET/$name"
  [ -s "$source_patch" ] || die "Required firewall4 patch missing: $source_patch"
  if [ -e "$target_patch" ]; then
    cmp -s "$source_patch" "$target_patch" || die "Conflicting firewall4 patch: $target_patch"
  else
    cp "$source_patch" "$target_patch"
  fi
done
grep -Fq 'sysfs_devtype' "$FW4_PATCH_TARGET/005-firewall4-harden-hw-offload-device-filtering.patch" || die "firewall4 sysfs devtype fallback missing"
grep -Fq "case 'macvlan':" "$FW4_PATCH_TARGET/006-firewall4-flowtable-macvlan-lowers.patch" || die "firewall4 macvlan lower-device support missing"

# The pinned series applies 191 first and 915-02 afterward. Patch 925 must
# retain 915-02's DSCP metadata input while carrying the shared skb priority
# as a separate argument for the FOE QID.
readonly AIROHA_QOS_BASE_PATCH="$AIROHA_PATCH_DIR/191-v7.2-net-airoha-add-preliminary-support-to-configure-tx-h.patch"
readonly AIROHA_QOS_DSCP_PATCH="$AIROHA_PATCH_DIR/915-02-net-airoha-Set-hw-QoS-parameter-according-to-the-pac.patch"
readonly AIROHA_PON_PPE_PATCH="$AIROHA_PATCH_DIR/925-net-airoha-add-PON-PPE-offload-metadata.patch"
[ -s "$AIROHA_QOS_BASE_PATCH" ] || die "Required upstream Airoha FOE QID patch 191 is missing"
[ -s "$AIROHA_QOS_DSCP_PATCH" ] || die "Required upstream Airoha DS-field patch 915-02 is missing"
grep -Fq 'int l4proto, u8 priority' "$AIROHA_QOS_BASE_PATCH" || die "Upstream Airoha patch 191 priority API changed"
grep -Fq 'AIROHA_FOE_QID' "$AIROHA_QOS_BASE_PATCH" || die "Upstream Airoha patch 191 FOE QID field missing"
grep -Fq 'priority = priority % AIROHA_NUM_QOS_QUEUES;' "$AIROHA_QOS_BASE_PATCH" || die "Upstream Airoha patch 191 no longer bounds FOE QID to eight queues"
grep -Fq 'int l4proto, u8 dsfield)' "$AIROHA_QOS_DSCP_PATCH" || die "Upstream Airoha patch 915-02 no longer carries the DS-field argument"
grep -Fq 'FIELD_PREP(AIROHA_FOE_IB2_DSCP, dsfield)' "$AIROHA_QOS_DSCP_PATCH" || die "Upstream Airoha patch 915-02 DSCP metadata field is missing"
grep -Fq 'int l4proto, u8 dsfield, u8 priority,' "$AIROHA_PON_PPE_PATCH" || die "PON PPE patch 925 does not keep DS field and shared priority separate"
grep -Fq 'u8 pse_port, channel;' "$AIROHA_PON_PPE_PATCH" || die "PON PPE patch 925 local queue declaration still shadows the shared priority"
grep -Fq '&data, l4proto, dsfield, priority,' "$AIROHA_PON_PPE_PATCH" || die "PON PPE patch 925 does not pass both DS field and shared priority"
echo "[OK] PON PPE patch 925 is rebased on the pinned 191 + 915-02 QoS API sequence."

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

# Sync reviewed AN7581 fixes from the pinned wuziwei/ponwrt-AN7581 snapshot.
# Local 999-series patches rebase current IPv6 SMAC/UPDMEM and LAN fast-path fixes.
# The pinned official 310-10 patch already disconnects phylink and uses
# port->lock for MIB stats. The old 310-11/310-12 contexts are already
# consumed by 310-10, so those duplicate patches must not be staged.
readonly AIROHA_REFERENCE_SYNC_PATCHES=(
  "609-03-clk-en7523-pci-gate-disable-must-not-sleep.patch"
  "745-net-pcs-airoha-extend-manual-rx-calib-to-E2-silicon.patch"
  "991-net-airoha-ppe-direct-cpu-programming-for-AN7581.patch"
  "746-net-dsa-mt7530-pre-deassert-phy-reset-gpios-before-mdio-scan.patch"
  "748-phy-airoha-an7581-select-usb-hsgmii-for-ethernet.patch"
  "934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch"
  "935-net-airoha-reset-cached-state-before-rebinding-flow.patch"
  "939-01-net-airoha-preserve-tx-retry-frames.patch"
  "940-05-udp-fraglist-propagate-dsfield-and-hop-limit.patch"
  "940-06-ipmr-validate-gso-mtu.patch"
  "941-01-net-airoha-npu-expose-cached-firmware-info.patch"
  "941-02-net-airoha-decode-ipv6-smac-metadata.patch"
  "946-04-net-airoha-use-explicit-pse-read-selector.patch"
  "947-net-airoha-initialize-lan-sram-congestion.patch"
  "947-net-airoha-initialize-wan-sram-congestion.patch"
  "950-net-airoha-report-software-tx-drops.patch"
  "951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch"
  "951-02-net-airoha-preserve-bridge-ttl.patch"
  "952-net-airoha-wire-rxcsum-feature-in-set-features.patch"
  "953-net-airoha-reuse-skb-dev-on-scattered-rx-fragments.patch"
  "995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch"
  "996-net-airoha-export-dual-qdma-runtime-telemetry.patch"
  "997-netfilter-carry-skb-priority-through-flowtable.patch"
  "998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch"
  "998-05-net-pcs-airoha-propagate-config-errors.patch"
  "998-06-net-pcs-airoha-recover-hsgmii-rx-lock.patch"
  "998-03-net-airoha-enable-an7581-qdma0-sram-wred.patch"
  "998-07-net-airoha-refuse-HW-programming-on-cross-ingress-L2-collision.patch"
  "998-08-net-airoha-share-fallback-mac-base-across-gdms.patch"
  "999-mt7530-trap-frames-to-conduit.patch"
  "999-02-net-airoha-disable-an7581-lan-fast-path.patch"
  "999-01-net-airoha-sync-ipv6-source-mac-updmem.patch"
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
grep -Fq 'airoha_qdma_debugfs_status_show' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "Dual-QDMA status debugfs implementation missing"
grep -Fq 'airoha_qdma_debugfs_rings_show' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "Per-ring QDMA telemetry implementation missing"
grep -Fq 'atomic64_inc(&q->rx_drop_desc);' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "RX descriptor drop accounting hook missing"
grep -Fq 'skb_get_effective_qos_priority(pkt->skb)' "$AIROHA_PATCH_DIR/997-netfilter-carry-skb-priority-through-flowtable.patch" || die "Flowtable shared skb priority call missing"
grep -Fq 'include/net/skb_qos_priority.h' "$AIROHA_PATCH_DIR/997-netfilter-carry-skb-priority-through-flowtable.patch" || die "Shared skb priority inline header missing"
grep -Fq 'priority_valid' "$AIROHA_PATCH_DIR/997-netfilter-carry-skb-priority-through-flowtable.patch" || die "Flowtable priority validity marker missing"
grep -Fq 'skb_get_effective_qos_priority(skb)' "$AIROHA_PATCH_DIR/998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch" || die "CPU path does not use the shared skb priority interface"
grep -Fq '#include <net/skb_qos_priority.h>' "$AIROHA_PATCH_DIR/998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch" || die "CPU driver does not include the shared skb priority header"
grep -Fq 'rule->priority_valid' "$AIROHA_PATCH_DIR/998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch" || die "PPE flow priority consumption missing"
grep -Fq 'REG_PPE_MTU(i, index)' "$AIROHA_PATCH_DIR/934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch" || die "All-PPE MTU update patch missing"
grep -Fq 'REG_UPDMEM_DATA(i)' "$AIROHA_PATCH_DIR/934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch" || die "All-PPE UPDMEM update patch missing"
grep -Fq 'AIROHA_FOE_STATE_BIND' "$AIROHA_PATCH_DIR/935-net-airoha-reset-cached-state-before-rebinding-flow.patch" || die "PPE flow rebind state repair missing"
grep -Fq 'ID_EN7581' "$AIROHA_PATCH_DIR/999-mt7530-trap-frames-to-conduit.patch" || die "MT7530 EN7581 conduit trap patch missing"
grep -Fq 'airoha_ppe_get_lan_smac_id' "$AIROHA_PATCH_DIR/999-01-net-airoha-sync-ipv6-source-mac-updmem.patch" || die "Dynamic IPv6 LAN SMAC lookup missing"
grep -Fq 'airoha_ppe_init_upd_mem' "$AIROHA_PATCH_DIR/999-01-net-airoha-sync-ipv6-source-mac-updmem.patch" || die "IPv6 UPDMEM refresh missing"
grep -Fq 'rule->is_bridge' "$AIROHA_PATCH_DIR/999-01-net-airoha-sync-ipv6-source-mac-updmem.patch" || die "IPv6 SMAC patch does not preserve bridge flow semantics"
grep -Fq 'bool is_bridge' "$AIROHA_PATCH_DIR/999-01-net-airoha-sync-ipv6-source-mac-updmem.patch" || die "IPv6 SMAC patch is not rebased on the bridge-flow API"
grep -Fq '!airoha_is_7581(eth) && airoha_is_lan_gdm_dev(dev)' "$AIROHA_PATCH_DIR/999-02-net-airoha-disable-an7581-lan-fast-path.patch" || die "AN7581 LAN fast-path exclusion missing"
grep -Fq 'q->queued + nr_frags >= q->ndesc' "$AIROHA_PATCH_DIR/939-01-net-airoha-preserve-tx-retry-frames.patch" || die "QDMA TX ring reservation before skb header mutation missing"
grep -Fq 'ipv4_change_dsfield(iph2, 0, iph->tos)' "$AIROHA_PATCH_DIR/940-05-udp-fraglist-propagate-dsfield-and-hop-limit.patch" || die "UDP IPv4 DS-field propagation missing"
grep -Fq 'ipv6_change_dsfield(iph2, 0, ipv6_get_dsfield(iph))' "$AIROHA_PATCH_DIR/940-05-udp-fraglist-propagate-dsfield-and-hop-limit.patch" || die "UDP IPv6 DS-field propagation missing"
grep -Fq 'skb_gso_validate_network_len(skb, mtu - encap)' "$AIROHA_PATCH_DIR/940-06-ipmr-validate-gso-mtu.patch" || die "IPv4 multicast GSO MTU validation missing"
grep -Fq 'airoha_fe_wr(eth, REG_FE_PSE_QUEUE_CFG_WR' "$AIROHA_PATCH_DIR/946-04-net-airoha-use-explicit-pse-read-selector.patch" || die "PSE read-only selector write missing"
grep -Fq 'dev_core_stats_tx_dropped_inc(owner_netdev);' "$AIROHA_PATCH_DIR/950-net-airoha-report-software-tx-drops.patch" || die "Core netdev TX-drop accounting missing"
grep -Fq 'CHECKSUM_NONE' "$AIROHA_PATCH_DIR/952-net-airoha-wire-rxcsum-feature-in-set-features.patch" || die "RXCSUM software-validation fallback missing"
grep -Fq 'netdev = q->skb->dev;' "$AIROHA_PATCH_DIR/953-net-airoha-reuse-skb-dev-on-scattered-rx-fragments.patch" || die "Scattered RX skb device ownership fix missing"
grep -Fq 'FIELD_GET(AIROHA_SCU_PRODUCT_ID, val) < 0x3' "$AIROHA_PATCH_DIR/745-net-pcs-airoha-extend-manual-rx-calib-to-E2-silicon.patch" || die "AN7581 E2 RX calibration guard missing"
grep -Fq 'mt7530_mdio_predeassert_phy_resets' "$AIROHA_PATCH_DIR/746-net-dsa-mt7530-pre-deassert-phy-reset-gpios-before-mdio-scan.patch" || die "MT7530 child-PHY reset pre-deassert hook missing"
grep -Fq 'AIROHA_SCU_SSUSB_HSGMII_SEL' "$AIROHA_PATCH_DIR/748-phy-airoha-an7581-select-usb-hsgmii-for-ethernet.patch" || die "AN7581 USB1/HSGMII SerDes selection missing"
grep -Fq 'airoha_pcs_config_failed' "$AIROHA_PATCH_DIR/998-05-net-pcs-airoha-propagate-config-errors.patch" || die "PCS configuration error propagation missing"
grep -Fq 'AIROHA_PCS_RECOVERY_TRIES' "$AIROHA_PATCH_DIR/998-06-net-pcs-airoha-recover-hsgmii-rx-lock.patch" || die "Bounded AN7581 HSGMII recovery policy missing"
grep -Fq 'fallback_mac_base_valid' "$AIROHA_PATCH_DIR/998-08-net-airoha-share-fallback-mac-base-across-gdms.patch" || die "Shared per-controller fallback MAC state missing"
grep -Fq 'mdelay(2)' "$AIROHA_PATCH_DIR/609-03-clk-en7523-pci-gate-disable-must-not-sleep.patch" || die "PCI clock atomic-context fix missing"
grep -Fq 'airoha_ppe_an7581_hw_init' "$AIROHA_PATCH_DIR/991-net-airoha-ppe-direct-cpu-programming-for-AN7581.patch" || die "AN7581 direct PPE initialization missing"
grep -Fq 'TXQ_CNGST_WRED_EN' "$AIROHA_PATCH_DIR/998-03-net-airoha-enable-an7581-qdma0-sram-wred.patch" || die "AN7581 QDMA0 hardware WRED enable missing"
grep -Fq 'airoha_ppe_foe_l2_claim' "$AIROHA_PATCH_DIR/998-07-net-airoha-refuse-HW-programming-on-cross-ingress-L2-collision.patch" || die "Cross-ingress L2 collision guard missing"
echo "[OK] Added AN7581 direct PPE init, cross-ingress L2 guard and atomic PCI clock disable fixes."

# Apply EPON/XG-PON driver recovery patches against the exact locked driver feed.
readonly PON_DRIVERS_SOURCE="$PWD/feeds/pon_drivers"
readonly PON_DRIVERS_PATCH_DIR="$GITHUB_WORKSPACE/patches/pon-drivers"
[ -d "$PON_DRIVERS_SOURCE/.git" ] || die "Pinned pon_drivers feed checkout missing"
[ "$(git -C "$PON_DRIVERS_SOURCE" rev-parse HEAD)" = "$PON_DRIVERS_COMMIT" ] || die "pon_drivers feed does not match upstream.lock"
for name in "01-pon-drivers-epon-laser-recovery.patch" "05-pon-drivers-xgpon-rx-mbi-recovery.patch"; do
  patch_file="$PON_DRIVERS_PATCH_DIR/$name"
  [ -s "$patch_file" ] || die "Reviewed PON driver patch missing: $patch_file"
  case "$name" in
    01-*) marker="$PON_DRIVERS_SOURCE/airoha-pon-frontends/src/airoha-en7572.c"; expected="EN7572_READY_CONFIRM" ;;
    05-*) marker="$PON_DRIVERS_SOURCE/airoha-xpon/src/airoha-xpon-xgpon.c"; expected="xgpon_rx_overrun_recovery" ;;
  esac
  if grep -Fq "$expected" "$marker"; then
    echo "[OK] $name already applied."
  else
    git -C "$PON_DRIVERS_SOURCE" apply --check "$patch_file" || die "PON driver patch does not apply cleanly: $name"
    git -C "$PON_DRIVERS_SOURCE" apply "$patch_file" || die "Failed to apply PON driver patch: $name"
  fi
done
grep -Fq 'reopen_holding' "$PON_DRIVERS_SOURCE/airoha-xpon/src/airoha-xpon-private.h" || die "EPON LLID reopen recovery missing"
grep -Fq 'xgpon_rx_overrun_recovery' "$PON_DRIVERS_SOURCE/airoha-xpon/src/airoha-xpon-xgpon.c" || die "XG-PON O5 recovery parameter missing"

# Apply LOID wire-format controls before the CTC and Huawei OMCI extensions.
readonly PON_USERSPACE_SOURCE="$PWD/feeds/pon_userspace"
readonly PON_USERSPACE_PATCH_DIR="$GITHUB_WORKSPACE/patches/pon-userspace"
[ -d "$PON_USERSPACE_SOURCE/.git" ] || die "Pinned pon_userspace feed checkout missing: $PON_USERSPACE_SOURCE"
[ "$(git -C "$PON_USERSPACE_SOURCE" rev-parse HEAD)" = "$PON_USERSPACE_COMMIT" ] || die "pon_userspace feed does not match upstream.lock"
for name in "02-pon-userspace-loid-padding-wire-view.patch" "07-pon-userspace-ctc-preserve-all-vlans.patch" "08-pon-userspace-huawei-omci-me.patch"; do
  patch_file="$PON_USERSPACE_PATCH_DIR/$name"
  [ -s "$patch_file" ] || die "Reviewed PON userspace patch missing: $patch_file"
  case "$name" in
    02-*) marker="$PON_USERSPACE_SOURCE/airoha-pon-daemons/src/src/config.rs"; expected="pub enum LoidPadding" ;;
    07-*) marker="$PON_USERSPACE_SOURCE/airoha-pon-daemons/src/src/oam/ctc.rs"; expected="MAX_VLAN_OBJECTS: usize = 32;" ;;
    08-*) marker="$PON_USERSPACE_SOURCE/airoha-pon-daemons/src/src/omci/schema.rs"; expected="CLASS_VENDOR_65346: u16 = 0xff42;" ;;
  esac
  if grep -Fq "$expected" "$marker"; then
    echo "[OK] $name already applied."
  else
    git -C "$PON_USERSPACE_SOURCE" apply --check "$patch_file" || die "PON userspace patch does not apply cleanly: $name"
    git -C "$PON_USERSPACE_SOURCE" apply "$patch_file" || die "Failed to apply PON userspace patch: $name"
  fi
done
grep -Fq 'pub enum LoidPadding' "$PON_USERSPACE_SOURCE/airoha-pon-daemons/src/src/config.rs" || die "LOID padding-side support missing"
grep -Fq 'loid_sent' "$PON_USERSPACE_SOURCE/airoha-pon-daemons/src/src/oam/control.rs" || die "LOID wire-byte telemetry missing"
grep -Fq 'MAX_VLAN_OBJECTS: usize = 32;' "$PON_USERSPACE_SOURCE/airoha-pon-daemons/src/src/oam/ctc.rs" || die "CTC multi-instance VLAN retention is missing"
grep -Fq 'CLASS_VENDOR_65346: u16 = 0xff42' "$PON_USERSPACE_SOURCE/airoha-pon-daemons/src/src/omci/schema.rs" || die "Huawei vendor OMCI entity definitions are missing"
grep -Fq 'mib.insert(CLASS_ANI_G, 1, ani_g);' "$PON_USERSPACE_SOURCE/airoha-pon-daemons/src/src/omci/mib.rs" || die "ANI-G instance and local T-CONT capacity are missing"
./scripts/feeds install -f -p pon_userspace airoha-pon-daemons

# Clamp procd's default watchdog timeout to the AN7581 hardware maximum (28 seconds).
readonly PROCD_PATCH_NAME="001-watchdog-clamp-default-to-device-limit.patch"
readonly PROCD_PATCH_SOURCE="$AIROHA_LOCAL_PATCH_DIR/$PROCD_PATCH_NAME"
readonly PROCD_PATCH_DIR="$PWD/package/system/procd/patches"
readonly PROCD_PATCH_TARGET="$PROCD_PATCH_DIR/$PROCD_PATCH_NAME"
[ -s "$PROCD_PATCH_SOURCE" ] || die "AN7581 watchdog procd patch missing: $PROCD_PATCH_SOURCE"
mkdir -p "$PROCD_PATCH_DIR"
if [ -e "$PROCD_PATCH_TARGET" ]; then
  cmp -s "$PROCD_PATCH_SOURCE" "$PROCD_PATCH_TARGET" || die "Conflicting procd watchdog patch already exists"
else
  cp "$PROCD_PATCH_SOURCE" "$PROCD_PATCH_TARGET"
fi
python3 - "$PWD/package/system/procd/Makefile" <<'PY'
from pathlib import Path
import re
import sys
path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
match = re.findall(r"^PKG_RELEASE:=(\d+)$", text, re.MULTILINE)
if match == ["4"]:
    pass
elif match == ["3"]:
    text, count = re.subn(r"^PKG_RELEASE:=3$", "PKG_RELEASE:=4", text, count=1, flags=re.MULTILINE)
    if count != 1:
        raise SystemExit("failed to bump procd PKG_RELEASE")
    path.write_text(text, encoding="utf-8")
else:
    raise SystemExit(f"unexpected procd PKG_RELEASE in {path}: {match}")
print("[OK] procd package release bumped for the AN7581 watchdog fix.")
PY
grep -Fq 'watchdog_limit_default_timeout' "$PROCD_PATCH_TARGET" || die "AN7581 watchdog timeout clamp missing"
grep -Fq 'wdt_drv_timeout = max_timeout' "$PROCD_PATCH_TARGET" || die "AN7581 watchdog maximum timeout clamp missing"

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

# The workflow installs every standard feed before running diy-part1.sh.
# Remove any pre-existing package-feed links so the pinned local copies below
# become the only active providers for these two packages.
find "$PWD/package/feeds" -mindepth 2 -maxdepth 2 -type l -name rtp2httpd -delete
find "$PWD/package/feeds" -mindepth 2 -maxdepth 2 -type l -name luci-app-rtp2httpd -delete
./scripts/feeds install -f -p custom rtp2httpd
./scripts/feeds install -f -p custom luci-app-rtp2httpd

# Confirm that every intentional custom-package override resolves to the
# repository-owned source, not merely to a same-named package from another feed.
for pkg in "$PKG_NAME" luci-app-hqos luci-app-pon-status rtp2httpd luci-app-rtp2httpd; do
  source_dir="$PWD/package/custom/$pkg"
  installed_path="$PWD/package/feeds/custom/$pkg"
  [ -f "$source_dir/Makefile" ] || die "Custom source missing for $pkg"
  [ -L "$installed_path" ] || die "Custom feed package was not installed as a feed link: $pkg"
  [ -f "$installed_path/Makefile" ] || die "Custom feed package Makefile is not reachable: $pkg"
  [ "$(readlink -f "$installed_path")" = "$(readlink -f "$source_dir")" ] || die "$pkg did not resolve to the repository-owned custom source"
  other_provider="$(find "$PWD/package/feeds" -mindepth 2 -maxdepth 2 -type l -name "$pkg" ! -path "$installed_path" -print -quit)"
  [ -z "$other_provider" ] || die "$pkg still has a competing feed provider: $other_provider"
done
echo "[OK] NPU, HQoS, ONU status and rtp2httpd packages resolve exclusively to repository-owned custom sources"

# Fix two upstream Kconfig dependency loops before prepare-tmpinfo/defconfig.
python3 "$GITHUB_WORKSPACE/scripts/fix-kconfig-recursive-deps.py" --source "$PWD"

# Register the repository-owned PPPoE Relay LuCI package as a dedicated local feed.
# This makes package metadata indexing point directly at the version-controlled source.
readonly PPP_RELAY_LOCAL="$GITHUB_WORKSPACE/package/local/luci-app-pppoe-relay"
readonly PPP_RELAY_FEED_LINE="src-link local $GITHUB_WORKSPACE/package/local"
[ -f "$PPP_RELAY_LOCAL/Makefile" ] || die "Local luci-app-pppoe-relay source is missing"
[ -f "$PWD/feeds/packages/net/rp-pppoe/Makefile" ] || die "rp-pppoe daemon package source is missing"
grep -Fq 'files/pppoe-relay.init $(1)/etc/init.d/pppoe-relay' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay no longer owns the expected init script"
python3 - "$PWD/feeds/packages/net/rp-pppoe/Makefile" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

def package_block(name):
    marker = f"define Package/{name}\n"
    start = source.find(marker)
    if start < 0:
        raise SystemExit(f"missing package definition: {name}")
    end = source.find("\ndefine Package/", start + len(marker))
    return source[start:] if end < 0 else source[start:end]

common = package_block("rp-pppoe-common")
relay = package_block("rp-pppoe-relay")
if not re.search(r"^\s*DEPENDS:=ppp\s*$", common, re.M):
    raise SystemExit("rp-pppoe-common does not declare DEPENDS:=ppp")
if not re.search(r"^\s*DEPENDS:=\+rp-pppoe-common\s*$", relay, re.M):
    raise SystemExit("rp-pppoe-relay does not declare DEPENDS:=+rp-pppoe-common")
if "files/pppoe-relay.init $(1)/etc/init.d/pppoe-relay" not in source:
    raise SystemExit("rp-pppoe-relay no longer installs /etc/init.d/pppoe-relay")
print("[OK] rp-pppoe-common -> ppp and rp-pppoe-relay -> rp-pppoe-common dependency edges verified")
PY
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
for p in kmod-airoha-xpon kmod-airoha-pon-frontend kmod-airoha-en7572 airoha-pond airoha-ponctl airoha-pon-debug luci-app-pon luci-app-iptv luci-app-ramfree luci-i18n-ramfree-zh-cn \
  luci-app-pon-status \
  "$PKG_NAME" luci-app-hqos rtp2httpd luci-app-rtp2httpd luci-i18n-rtp2httpd-zh-cn \
  luci-i18n-airoha-npu-zh-cn \
  luci-app-pppoe-relay luci-i18n-pppoe-relay-zh-cn \
  luci-compat rp-pppoe-common rp-pppoe-relay ppp \
  openssh-sftp-server; do
  grep -qx "Package: $p" tmp/.packageinfo || { grep -n -A8 -B2 "$p" tmp/.packageinfo || true; die "$p not indexed"; }
done
for p in luci-app-ramfree luci-i18n-ramfree-zh-cn; do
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
