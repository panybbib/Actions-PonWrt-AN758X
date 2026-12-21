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

readonly AIROHA_LOCAL_PATCH_DIR="$GITHUB_WORKSPACE/patches/xg-040g-md"
[ -d "$AIROHA_LOCAL_PATCH_DIR" ] || die "Missing local Airoha patch directory: $AIROHA_LOCAL_PATCH_DIR"
# Fail fast on malformed patches before package preparation and kernel staging.
python3 "$GITHUB_WORKSPACE/scripts/check-unified-diff-patches.py" "$AIROHA_LOCAL_PATCH_DIR"
echo "[OK] Validated local Airoha patch series before staging."

# Pin the generated APK distfeeds.list to the six supported Vsean feeds.
python3 "$GITHUB_WORKSPACE/scripts/patch-distfeeds-list.py" --source "$PWD"

# Stage the reviewed firewall4 per-device hardware-offload patch against the
# exact firewall4 source revision pinned by the official ImmortalWrt base.
readonly FIREWALL4_DIR="$PWD/package/network/config/firewall4"
readonly FIREWALL4_PATCH_SOURCE="$GITHUB_WORKSPACE/patches/xg-040g-md/005-firewall4-per-device-hw-offload.patch"
readonly FIREWALL4_PATCH_TARGET="$FIREWALL4_DIR/patches/005-firewall4-per-device-hw-offload.patch"
[ -f "$FIREWALL4_DIR/Makefile" ] || die "Missing firewall4 package source directory"
grep -Fq 'PKG_SOURCE_VERSION:=3722eadc088c3ab81389596ca9796112b436583a' "$FIREWALL4_DIR/Makefile" || die "firewall4 source revision changed; rebase patch 005 before building"
[ -s "$FIREWALL4_PATCH_SOURCE" ] || die "Required firewall4 patch 005 is missing"
mkdir -p "$FIREWALL4_DIR/patches"
if [ -e "$FIREWALL4_PATCH_TARGET" ]; then
  cmp -s "$FIREWALL4_PATCH_SOURCE" "$FIREWALL4_PATCH_TARGET" || die "Conflicting firewall4 patch 005 already exists"
else
  cp "$FIREWALL4_PATCH_SOURCE" "$FIREWALL4_PATCH_TARGET"
fi
grep -Fq 'resolve_offload_devtype' "$FIREWALL4_PATCH_TARGET" || die "firewall4 patch 005 sysfs devtype fallback is missing"
grep -Fq 'Hardware flow offload probe failed for' "$FIREWALL4_PATCH_TARGET" || die "firewall4 patch 005 per-device isolation is missing"
grep -Fq 'nft -f -' "$FIREWALL4_PATCH_TARGET" || die "firewall4 patch 005 must exercise real TC flowtable binding"
! grep -Eq '^\+.*nft -c' "$FIREWALL4_PATCH_TARGET" || die "firewall4 patch 005 must not use syntax-only checks as hardware capability probes"
echo "[OK] Staged firewall4 patch 005 for pinned source 3722eadc088c."

# Rebase the upstream fullcone patch 001 against the pinned firewall4 source.
# Keep the final fw4.uc hunk anchored only on the exact changed code. The old
# broad context spans zone.related_l3devs, which changed in this pinned source;
# trimming it prevents GNU patch from silently accepting fuzz.
readonly FIREWALL4_FULLCONE_PATCH_TARGET="$FIREWALL4_DIR/patches/001-firewall4-add-support-for-fullcone-nat.patch"
[ -s "$FIREWALL4_FULLCONE_PATCH_TARGET" ] || die "Required upstream firewall4 fullcone patch 001 is missing"
python3 - "$FIREWALL4_FULLCONE_PATCH_TARGET" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
old_header = "@@ -2299,10 +2355,23 @@ return {"
new_header = "@@ -2409,7 +2465,20 @@ return {"
if new_header not in text:
    if old_header not in text:
        raise SystemExit("firewall4 patch 001 hunk header changed; manual rebase required")
    old = (
        " \t\tzone.related_subnets = related_subnets;\n"
        " \t\tzone.related_physdevs = related_physdevs;\n"
        " \n"
        "-\t\tif (zone.masq || zone.masq6)\n"
        "+\t\tif (zone.masq) {\n"
    )
    new = (
        "-\t\tif (zone.masq || zone.masq6)\n"
        "+\t\tif (zone.masq) {\n"
    )
    if old not in text:
        raise SystemExit("firewall4 patch 001 final hunk context changed; manual rebase required")
    text = text.replace(old, new, 1)
    text = text.replace(old_header, new_header, 1)
path.write_text(text, encoding="utf-8")
if new_header not in text:
    raise SystemExit("firewall4 patch 001 final hunk was not normalized")
if "zone.related_subnets = related_subnets;" in text[text.index(new_header):]:
    raise SystemExit("firewall4 patch 001 final hunk still carries unstable zone context")
print("[OK] Normalized firewall4 patch 001 final hunk to exact, minimal zero-fuzz context.")
PY
grep -Fq '@@ -2409,7 +2465,20 @@ return {' "$FIREWALL4_FULLCONE_PATCH_TARGET" || die "firewall4 patch 001 zero-fuzz hunk header missing"
echo "[OK] Rebased upstream firewall4 fullcone patch 001 with minimal context for pinned source."

# Patch only the pinned odhcpd revision used by this ImmortalWrt baseline.
bash "$GITHUB_WORKSPACE/scripts/prepare-odhcpd-dynamic-pd-pool.sh"

# Replace the stock LuCI AdGuard Home package with the pinned kenzok8 source.
bash "$GITHUB_WORKSPACE/scripts/replace-luci-app-adguardhome.sh"

# Avoid treating iptables-nft compatibility rules as legacy iptables rules in LuCI.
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-nftables-legacy-detection.py" --source "$PWD"
# Complete Simplified Chinese strings in the Dashboard temperature tab and history chart.
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-dashboard-temperature-zh.py" "$PWD/feeds/luci/modules/luci-mod-dashboard/po/zh_Hans/dashboard.po"
bash "$GITHUB_WORKSPACE/scripts/prepare-luci-app-pon-status.sh"

# Apply the reviewed CTC multi-VLAN and Huawei vendor-OMCI fixes against the
# exact pinned pon-userspace feed snapshot. These patches are independent of
# the kernel/PPE series and are idempotent on reused build trees.
readonly PON_USERSPACE_PATCH_DIR="$GITHUB_WORKSPACE/patches/xg-040g-md"
readonly PON_USERSPACE_PATCHES=(
  "07-pon-userspace-ctc-preserve-all-vlans.patch"
  "08-pon-userspace-huawei-omci-me.patch"
)
[ -d "$PWD/feeds/pon_userspace" ] || die "Pinned pon_userspace feed is missing"
pon_userspace_head="$(git -C "$PWD/feeds/pon_userspace" rev-parse HEAD)"
[ "$pon_userspace_head" = "$PON_USERSPACE_COMMIT" ] || die "pon_userspace feed revision mismatch: expected $PON_USERSPACE_COMMIT, got $pon_userspace_head"
for name in "${PON_USERSPACE_PATCHES[@]}"; do
  source_patch="$PON_USERSPACE_PATCH_DIR/$name"
  [ -s "$source_patch" ] || die "Required PON userspace patch missing: $source_patch"
  case "$name" in
    07-pon-userspace-ctc-preserve-all-vlans.patch)
      marker_file="$PWD/feeds/pon_userspace/airoha-pon-daemons/src/src/oam/ctc.rs"
      marker_text="MAX_VLAN_OBJECTS"
      ;;
    08-pon-userspace-huawei-omci-me.patch)
      marker_file="$PWD/feeds/pon_userspace/airoha-pon-daemons/src/src/omci/schema.rs"
      marker_text="CLASS_VENDOR_65346"
      ;;
  esac
  [ -f "$marker_file" ] || die "PON userspace patch target missing: $marker_file"
  if grep -Fq "$marker_text" "$marker_file"; then
    echo "[OK] PON userspace patch already applied: $name"
  else
    git -C "$PWD/feeds/pon_userspace" apply --check "$source_patch" || die "PON userspace patch does not apply cleanly: $name"
    git -C "$PWD/feeds/pon_userspace" apply "$source_patch" || die "Failed to apply PON userspace patch: $name"
    grep -Fq "$marker_text" "$marker_file" || die "PON userspace patch postcondition failed: $name"
    echo "[OK] Applied PON userspace patch: $name"
  fi
done

# NET_AIROHA_FLOW_STATS enables optional PPE flow counters; it is not the
# software/hardware flow-offload switch. Keep it disabled for the first PPE
# offload experiment so PPE initialization does not depend on NPU stats support.
readonly AIROHA_KERNEL_CONFIG="$PWD/target/linux/airoha/an7581/config-6.18"
[ -f "$AIROHA_KERNEL_CONFIG" ] || die "Missing AN7581 Linux kernel config fragment: $AIROHA_KERNEL_CONFIG"
flow_stats_entries="$(awk '/^(CONFIG_NET_AIROHA_FLOW_STATS=.*|# CONFIG_NET_AIROHA_FLOW_STATS is not set)$/ { n++ } END { print n+0 }' "$AIROHA_KERNEL_CONFIG")"

# The pinned ImmortalWrt board fragment omits required AN7581 runtime
# observability and ARM64 AES acceleration selections. Normalize all four
# symbols together before the strict checks; KERNEL_MODE_NEON is def_bool y
# on arm64, satisfying the AES NEON drivers' Kconfig dependency.
python3 - "$AIROHA_KERNEL_CONFIG" <<'PY'
from pathlib import Path
import re, sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
required = (
    "CONFIG_WATCHDOG_SYSFS",
    "CONFIG_CRYPTO_AES_ARM64",
    "CONFIG_CRYPTO_AES_ARM64_BS",
    "CONFIG_CRYPTO_AES_ARM64_NEON_BLK",
)
for symbol in required:
    pattern = re.compile(
        rf"^(?:{re.escape(symbol)}=.*|# {re.escape(symbol)} is not set)$",
        re.M,
    )
    matches = pattern.findall(text)
    if len(matches) > 1:
        raise SystemExit(f"duplicate {symbol} entries in AN7581 kernel config")
    if matches:
        text = pattern.sub(f"{symbol}=y", text, count=1)
    else:
        text = text.rstrip() + chr(10) + f"{symbol}=y" + chr(10)

path.write_text(text, encoding="utf-8")
for symbol in required:
    if len(re.findall(rf"^{re.escape(symbol)}=y$", text, re.M)) != 1:
        raise SystemExit(f"failed to enable exactly one {symbol}")
PY
for option in CONFIG_CRYPTO_AES_ARM64 CONFIG_CRYPTO_AES_ARM64_BS CONFIG_CRYPTO_AES_ARM64_NEON_BLK; do
  grep -Fxq "$option=y" "$AIROHA_KERNEL_CONFIG" || die "$option must be enabled for AN7581"
done
grep -Fxq 'CONFIG_WATCHDOG_SYSFS=y' "$AIROHA_KERNEL_CONFIG" || die "CONFIG_WATCHDOG_SYSFS must be enabled for AN7581"
echo "[OK] AN7581 watchdog sysfs and ARM64 AES/NEON acceleration are enabled."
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
# The local Airoha patch series was validated at script entry, before package preparation.
readonly AIROHA_PON_PATCHES=(
  "202-28-pinctrl-airoha-an7581-split-pon-tx-disable-gpio.patch"
  "608-net-pcs-airoha-add-AN7581-PON-line-modes.patch"
  "922-net-airoha-add-AN7581-PON-data-and-control-paths.patch"
  "923-net-airoha-complete-AN7581-PON-GDM-control-and-TX-path.patch"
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
grep -Fq 'e->smac_entry = smac_entry;' "$AIROHA_PON_PPE_PATCH" || die "PON PPE patch 925 must retain the SMAC reference supplied by the preceding allocator patch"
grep -Fq 'e->smac_entry = smac_entry;' "$AIROHA_PON_PPE_PATCH" || die "PON PPE patch 925 must retain the SMAC reference in each flow entry"
grep -Fq 'INIT_LIST_HEAD(&e->gc_node);' "$AIROHA_PON_PPE_PATCH" || die "PON PPE patch 925 must initialize egress-flow GC linkage"
grep -Fq 'airoha_ppe_smac_put(eth, e->smac_entry);' "$AIROHA_PON_PPE_PATCH" || die "PON bearer invalidation must release the retained SMAC reference"
echo "[OK] PON PPE patch 925 is rebased on the pinned 191 + 915-02 QoS API sequence and the preceding SMAC allocator."

# Official ImmortalWrt already supplies the reviewed RX ring-size and LRO patches.
readonly AIROHA_LRO_PATCH="$AIROHA_PATCH_DIR/194-v7.2-net-airoha-add-LRO-offload-support.patch"
[ -f "$AIROHA_LRO_PATCH" ] || die "Required upstream Airoha LRO patch 194 is missing"
grep -Fq 'NETIF_F_LRO' "$AIROHA_LRO_PATCH" || die "Airoha LRO patch content mismatch"
grep -Fq 'From e84b89f17a12a7cfc526eb1c18ac02e8777e18c9 ' "$AIROHA_RING_PATCH" || die "Unexpected patch 182 revision"

# Preserve the official DTS baseline and add only the Nokia PON hardware wiring / NVMEM cells.
python3 "$GITHUB_WORKSPACE/scripts/patch-pon-dts.py" --source "$PWD"

# The official ImmortalWrt AN7581 board script omits the Nokia MD PON WAN mapping and LAN1 LED.
# Keep the four copper ports as LAN, expose pon0 as WAN, and add the MD-only LAN1 LED.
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
# Routed IPv6 source-MAC identity is handled by the earlier 161-01-z
# per-egress allocator; do not stage the superseded 999-01 selector patch.
# The AN7581 LAN fast-path exclusion is rebased locally.
# The pinned official 310-10 patch already disconnects phylink and uses
# port->lock for MIB stats. The old 310-11/310-12 contexts are already
# consumed by 310-10, so those duplicate patches must not be staged.
readonly AIROHA_REFERENCE_SYNC_PATCHES=(
  "934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch"
  "935-net-airoha-reset-cached-state-before-rebinding-flow.patch"
  "939-01-net-airoha-preserve-tx-retry-frames.patch"
  "940-05-udp-fraglist-propagate-dsfield-and-hop-limit.patch"
  "940-06-ipmr-validate-gso-mtu.patch"
  "941-01-net-airoha-npu-expose-cached-firmware-info.patch"
  "941-02-net-airoha-decode-ipv6-smac-metadata.patch"
  "947-net-airoha-initialize-lan-sram-congestion.patch"
  "947-net-airoha-initialize-wan-sram-congestion.patch"
  "950-net-airoha-report-software-tx-drops.patch"
  "946-04-net-airoha-use-explicit-pse-read-selector.patch"
  "951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch"
  "951-02-net-airoha-preserve-bridge-ttl.patch"
  "952-net-airoha-wire-rxcsum-feature-in-set-features.patch"
  "953-net-airoha-reuse-skb-dev-on-scattered-rx-fragments.patch"
  "991-net-airoha-ppe-direct-cpu-programming-for-AN7581.patch"
  "995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch"
  "996-net-airoha-export-dual-qdma-runtime-telemetry.patch"
  "996-net-airoha-fix-ipv6-bridge-smac.patch"
  "996-z-net-airoha-count-rx-drop-descriptors.patch"
  "996-zz-net-airoha-export-read-only-gdm-port-map.patch"
  "997-netfilter-carry-skb-priority-through-flowtable.patch"
  "998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch"
  "998-01-net-airoha-disable-an7581-lan-fast-path.patch"
  "998-05-net-pcs-airoha-propagate-config-errors.patch"
  "998-06-net-pcs-airoha-recover-hsgmii-rx-lock.patch"
  "999-mt7530-trap-frames-to-conduit.patch"
  "1000-net-airoha-serialize-updmem-source-mac-writes.patch"
  # 1001 is staged separately between upstream patches 161-01 and 161-02.
)
# The base series applies upstream patch 185 before the AN7581 CPU-init patch 991.
# Preserve the loop-local err introduced/retained by 185; deleting it leaves an
# undeclared identifier in airoha_ppe_flush_sram_entries() and breaks kernel build.
readonly AIROHA_PPE_CPU_INIT_PATCH="$AIROHA_LOCAL_PATCH_DIR/991-net-airoha-ppe-direct-cpu-programming-for-AN7581.patch"
[ -s "$AIROHA_PPE_CPU_INIT_PATCH" ] || die "Required local PPE CPU-init patch missing: $AIROHA_PPE_CPU_INIT_PATCH"
python3 - "$AIROHA_PPE_CPU_INIT_PATCH" <<'PY'
from pathlib import Path
import re
import sys

text = Path(sys.argv[1]).read_text(encoding="utf-8")
if "-\t\tint err;" in text:
    raise SystemExit("PPE CPU-init patch must not delete the loop-local SRAM flush err variable")
marker_re = re.compile(r"^@@ -1629,6 \+1632,\d+ @@ static int airoha_ppe_flush_sram_entries$", re.M)
match = marker_re.search(text)
if not match:
    raise SystemExit("PPE CPU-init patch is missing the rebased SRAM flush insertion hunk")
start = match.start()
next_hunk = text.find("\n@@ ", match.end())
if next_hunk < 0:
    next_hunk = len(text)
hunk = text[start:next_hunk]
if " \treturn 0;" not in hunk:
    raise SystemExit("PPE CPU-init patch must preserve upstream patch 185's return-0 context")
cpu_map = "airoha_ppe_set_cpu_port(dev, ppe_id, fport);"
if cpu_map not in text or "airoha_get_fe_port(dev)" not in text:
    raise SystemExit("PPE CPU-init patch must restore CPU ports per GDM device/QDMA mapping")
print("[OK] PPE CPU-init patch preserves upstream 185 SRAM flush error scope.")
PY

# Remove a stale copy from a reused build tree as well: 999-02 remains deferred.
readonly AIROHA_DEFERRED_FAST_PATH_PATCH="$AIROHA_PATCH_DIR/999-02-net-airoha-disable-an7581-lan-fast-path.patch"
rm -f "$AIROHA_DEFERRED_FAST_PATH_PATCH"
[ ! -e "$AIROHA_DEFERRED_FAST_PATH_PATCH" ] || die "Deferred AN7581 LAN fast-path patch must not enter the active kernel series"
# Keep the unvalidated AN7581 QDMA0 WRED enablement out of reused build trees.
readonly AIROHA_DEFERRED_QDMA0_WRED_PATCH="$AIROHA_PATCH_DIR/998-03-net-airoha-enable-an7581-qdma0-sram-wred.patch"
rm -f "$AIROHA_DEFERRED_QDMA0_WRED_PATCH"
[ ! -e "$AIROHA_DEFERRED_QDMA0_WRED_PATCH" ] || die "Deferred AN7581 QDMA0 WRED patch must not enter the active kernel series"
[ -s "$AIROHA_PATCH_DIR/310-10-net-airoha-add-phylink-support.patch" ] || die "Required AN7581 phylink foundation patch 310-10 is missing"
grep -Fq 'phylink_disconnect_phy(dev->phylink);' "$AIROHA_PATCH_DIR/310-10-net-airoha-add-phylink-support.patch" || die "Official 310-10 no longer disconnects phylink during device stop"
grep -Fq 'spin_lock(&port->lock);' "$AIROHA_PATCH_DIR/310-10-net-airoha-add-phylink-support.patch" || die "Official 310-10 no longer provides the shared MIB port lock"
grep -Fq 'spin_unlock(&port->lock);' "$AIROHA_PATCH_DIR/310-10-net-airoha-add-phylink-support.patch" || die "Official 310-10 shared MIB port lock unlock missing"
for name in "${AIROHA_REFERENCE_SYNC_PATCHES[@]}"; do
  source_patch="$AIROHA_LOCAL_PATCH_DIR/$name"
  target_patch="$AIROHA_PATCH_DIR/$name"
  [ -s "$source_patch" ] || die "Reviewed upstream Airoha patch missing: $source_patch"
  case "$name" in
    996-net-airoha-export-dual-qdma-runtime-telemetry.patch|996-z-net-airoha-count-rx-drop-descriptors.patch)
      # These two patches are intentionally rebased against the PON-modified
      # source and must replace the stock telemetry patch / add its ordered
      # follow-up. A cmp-only policy would silently keep the stale upstream 996.
      install -m 0644 "$source_patch" "$target_patch"
      cmp -s "$source_patch" "$target_patch" || die "Failed to stage exact repository QDMA telemetry patch: $name"
      echo "[OK] Installed repository-rebased QDMA telemetry patch: $name"
      ;;
    *)
      if [ -e "$target_patch" ]; then
        cmp -s "$source_patch" "$target_patch" || die "Conflicting upstream Airoha patch already exists: $target_patch"
      else
        cp "$source_patch" "$target_patch"
      fi
      ;;
  esac
done
# Enforce the reviewed AN7581 PPE/CDM invariants after staging the reference patches.
readonly AIROHA_RXCSUM_PATCH="$AIROHA_PATCH_DIR/952-net-airoha-wire-rxcsum-feature-in-set-features.patch"
readonly AIROHA_NBQ_PATCH="$AIROHA_PATCH_DIR/927-net-airoha-select-NBQ-for-PPE-egress-on-external-SerDes.patch"
readonly AIROHA_FASTPATH_PATCH="$AIROHA_PATCH_DIR/998-01-net-airoha-disable-an7581-lan-fast-path.patch"
grep -Fq 'airoha_is_7581(dev->eth) && airoha_is_lan_gdm_dev(dev)' "$AIROHA_RXCSUM_PATCH" || die "AN7581 GDM1 RXCSUM default-off guard missing"
grep -Fq 'features &= ~NETIF_F_RXCSUM;' "$AIROHA_RXCSUM_PATCH" || die "AN7581 GDM1 RXCSUM feature mask missing"
grep -Fq 'ppe2_enabled = eth->soc->num_ppe > 1;' "$AIROHA_PPE_CPU_INIT_PATCH" || die "PPE table/hash configuration must follow the target dual-PPE topology"
! grep -Fq 'ppe2_was_enabled' "$AIROHA_PPE_CPU_INIT_PATCH" || die "PPE2 initialization must not depend on pre-init enable state"
grep -Fq 'airoha_ppe_set_cpu_port(dev, ppe_id, fport);' "$AIROHA_PPE_CPU_INIT_PATCH" || die "AN7581 PPE init must restore per-GDM CPU-port/QDMA mapping"
grep -Fq 'airoha_get_fe_port(dev)' "$AIROHA_PPE_CPU_INIT_PATCH" || die "AN7581 PPE init must derive the CPU port from each GDM device"
! grep -Fq 'REG_PPE_DFT_CPORT_BASE(i), 0x00000500' "$AIROHA_PPE_CPU_INIT_PATCH" || die "AN7581 PPE init/deinit must not overwrite per-GDM CPU-port mappings"
grep -Fq 'dsa_port < 0' "$AIROHA_NBQ_PATCH" || die "SerDes NBQ selection must not overlap the DSA-port NBQ field"
grep -Fq '!airoha_is_7581(eth) && airoha_is_lan_gdm_dev(dev)' "$AIROHA_FASTPATH_PATCH" || die "AN7581-specific LAN fast-path exclusion missing"
! grep -Fq 'airoha_fe_clear(eth, REG_PPE_PPE_FLOW_CFG' "$AIROHA_FASTPATH_PATCH" || die "Do not alter global PPE enable/configuration from the LAN fast-path patch"
echo "[OK] AN7581 GDM1 RXCSUM, dual-PPE init, SerDes NBQ and LAN fast-path invariants verified."
# Clamp procd's implicit watchdog timeout to the AN7581 watchdog0 maximum.
readonly PROCD_WATCHDOG_PATCH_NAME="001-watchdog-clamp-default-to-device-limit.patch"
readonly PROCD_WATCHDOG_SOURCE="$AIROHA_LOCAL_PATCH_DIR/$PROCD_WATCHDOG_PATCH_NAME"
readonly PROCD_WATCHDOG_DIR="$PWD/package/system/procd/patches"
[ -s "$PROCD_WATCHDOG_SOURCE" ] || die "Reviewed procd watchdog timeout patch is missing"
mkdir -p "$PROCD_WATCHDOG_DIR"
if [ -e "$PROCD_WATCHDOG_DIR/$PROCD_WATCHDOG_PATCH_NAME" ]; then
  cmp -s "$PROCD_WATCHDOG_SOURCE" "$PROCD_WATCHDOG_DIR/$PROCD_WATCHDOG_PATCH_NAME" || die "Conflicting procd watchdog patch exists"
else
  cp "$PROCD_WATCHDOG_SOURCE" "$PROCD_WATCHDOG_DIR/$PROCD_WATCHDOG_PATCH_NAME"
fi
grep -Fq 'watchdog0/max_timeout' "$PROCD_WATCHDOG_DIR/$PROCD_WATCHDOG_PATCH_NAME" || die "procd watchdog max_timeout clamp missing"

# The SMAC allocator consumes the registered airoha_gdm_dev API introduced
# by 161-01. Stage it after 161-01 but before 161-02 rewrites the QDMA owner
# and header prototypes; its indexed writer uses dev->eth and survives 161-02.
readonly AIROHA_SMAC_SOURCE_PATCH="$AIROHA_LOCAL_PATCH_DIR/1001-net-airoha-allocate-per-egress-ipv6-smac-slots.patch"
readonly AIROHA_SMAC_PATCH_NAME="161-01-z-net-airoha-allocate-per-egress-ipv6-smac-slots.patch"
readonly AIROHA_SMAC_PATCH="$AIROHA_PATCH_DIR/$AIROHA_SMAC_PATCH_NAME"
readonly AIROHA_GDM_DEV_PATCH_NAME="161-01-v7.2-net-airoha-Introduce-airoha_gdm_dev-struct.patch"
readonly AIROHA_GDM_QDMA_PATCH_NAME="161-02-v7.2-net-airoha-Move-airoha_qdma-pointer-in-airoha_gdm_de.patch"
[ -s "$AIROHA_SMAC_SOURCE_PATCH" ] || die "Reviewed IPv6 SMAC allocator patch is missing"
[ -s "$AIROHA_PATCH_DIR/$AIROHA_GDM_DEV_PATCH_NAME" ] || die "Upstream GDM device foundation patch 161-01 is missing"
[ -s "$AIROHA_PATCH_DIR/$AIROHA_GDM_QDMA_PATCH_NAME" ] || die "Upstream QDMA ownership patch 161-02 is missing"
[[ "$AIROHA_GDM_DEV_PATCH_NAME" < "$AIROHA_SMAC_PATCH_NAME" &&
   "$AIROHA_SMAC_PATCH_NAME" < "$AIROHA_GDM_QDMA_PATCH_NAME" ]] || die "IPv6 SMAC patch must apply between upstream 161-01 and 161-02"
rm -f "$AIROHA_SMAC_PATCH"
install -m 0644 "$AIROHA_SMAC_SOURCE_PATCH" "$AIROHA_SMAC_PATCH"
grep -Fq 'airoha_is_valid_gdm_dev' "$AIROHA_SMAC_PATCH" || die "SMAC allocator does not validate GDM netdev private data"
! grep -Fq 'airoha_is_valid_gdm_port' "$AIROHA_SMAC_PATCH" || die "Obsolete GDM-port validation API remains in SMAC allocator"
echo "[OK] IPv6 SMAC allocator is staged against the registered GDM-device API."

# The routed IPv6 flow callback and netdev MAC setup both write the shared
# UPDMEM DATA/CTRL registers. Require the dedicated leaf lock in the staged patch.
readonly AIROHA_UPDMEM_PATCH="$AIROHA_PATCH_DIR/1000-net-airoha-serialize-updmem-source-mac-writes.patch"
grep -Fq "static DEFINE_MUTEX(updmem_mutex);" "$AIROHA_UPDMEM_PATCH" || die "UPDMEM serialization mutex missing"
grep -Fq "mutex_lock(&updmem_mutex);" "$AIROHA_UPDMEM_PATCH" || die "UPDMEM lock acquisition missing"
grep -Fq "mutex_unlock(&updmem_mutex);" "$AIROHA_UPDMEM_PATCH" || die "UPDMEM lock release missing"
echo "[OK] PPE UPDMEM two-word writes are serialized across callers."

readonly AIROHA_SCATTER_RX_PATCH="$AIROHA_PATCH_DIR/953-net-airoha-reuse-skb-dev-on-scattered-rx-fragments.patch"
grep -Fq 'NETIF_F_RXCSUM' "$AIROHA_RXCSUM_PATCH" || die "RX checksum feature switch patch missing"
grep -Fq 'REG_GDM_FWD_CFG(port->id)' "$AIROHA_RXCSUM_PATCH" || die "GDM hardware checksum mask synchronization missing"
grep -Fq 'CHECKSUM_NONE' "$AIROHA_RXCSUM_PATCH" || die "Software checksum fallback missing"
grep -Fq 'netdev = q->skb->dev' "$AIROHA_SCATTER_RX_PATCH" || die "Scattered RX continuation must reuse the active skb device"
grep -Fq 'pon_control = false' "$AIROHA_SCATTER_RX_PATCH" || die "Scattered RX fallback must not misclassify a continuation as PON control"
echo "[OK] RX checksum control and scattered RX continuation fallback are staged."
readonly AIROHA_TX_RETRY_PATCH="$AIROHA_PATCH_DIR/939-01-net-airoha-preserve-tx-retry-frames.patch"
readonly AIROHA_IPMR_GSO_PATCH="$AIROHA_PATCH_DIR/940-06-ipmr-validate-gso-mtu.patch"
readonly AIROHA_TX_DROPS_PATCH="$AIROHA_PATCH_DIR/950-net-airoha-report-software-tx-drops.patch"
grep -Fq 'pskb_may_pull(skb, ETH_HLEN + MTK_HDR_LEN)' "$AIROHA_TX_RETRY_PATCH" || die "QDMA TX retry patch must validate/pull DSA headers"
grep -Fq 'q->queued + nr_frags' "$AIROHA_TX_RETRY_PATCH" || die "QDMA TX retry patch must reserve ring capacity before skb mutation"
grep -Fq 'skb_gso_validate_network_len' "$AIROHA_IPMR_GSO_PATCH" || die "IPv4 multicast GSO MTU validation is missing"
grep -Fq 'dev_core_stats_tx_dropped_inc(owner_netdev)' "$AIROHA_TX_DROPS_PATCH" || die "Airoha software TX drops must use core per-CPU stats"
[[ "$AIROHA_TX_RETRY_PATCH" < "$AIROHA_TX_DROPS_PATCH" ]] || die "Airoha TX retry patch must precede software TX drop accounting"
echo "[OK] AN7581 QDMA TX retry, multicast GSO MTU, and software TX drop fixes are staged."
# Validate the exact staged telemetry patches too; validating only the source
# overlay would miss a failed or stale copy in the build tree.
python3 "$GITHUB_WORKSPACE/scripts/check-unified-diff-patches.py" \
  "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" \
  "$AIROHA_PATCH_DIR/996-z-net-airoha-count-rx-drop-descriptors.patch"
# The kernel patch series uses lexical filename order: 996-net before 996-z,
# so the RX-drop follow-up sees the PON-aware, telemetry-instrumented function.
[[ "996-net-airoha-export-dual-qdma-runtime-telemetry.patch" < "996-z-net-airoha-count-rx-drop-descriptors.patch" ]] || die "QDMA telemetry patch order is invalid"
# 941-02 decodes metadata fields defined by the earlier IPv6 PPPoE patch 931.
grep -Fq 'AIROHA_FOE_MAC_SMAC_ID' "$AIROHA_PATCH_DIR/941-02-net-airoha-decode-ipv6-smac-metadata.patch" || die "IPv6 SMAC selector decoder missing"
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' "$AIROHA_PATCH_DIR/941-02-net-airoha-decode-ipv6-smac-metadata.patch" || die "IPv6 PPPoE SID decoder missing"
grep -Fq 'hwe.ipv6.l2.src_mac_hi &= AIROHA_FOE_MAC_SMAC_ID |' "$AIROHA_PATCH_DIR/$AIROHA_IPV6_PPPOE_PATCH" || die "IPv6 subflow commit must preserve the per-egress SMAC selector"
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID;' "$AIROHA_PATCH_DIR/$AIROHA_IPV6_PPPOE_PATCH" || die "IPv6 subflow commit must preserve PPPoE session metadata"
! grep -Eq '^\+.*FIELD_PREP\(AIROHA_FOE_MAC_SMAC_ID,' "$AIROHA_PATCH_DIR/$AIROHA_IPV6_PPPOE_PATCH" || die "IPv6 subflow commit must not overwrite the allocated SMAC selector"
grep -Fq 'airoha_qdma_init_lan_sram_congestion' "$AIROHA_PATCH_DIR/947-net-airoha-initialize-lan-sram-congestion.patch" || die "AN7581 LAN SRAM congestion helper missing"
grep -Fq 'airoha_qdma_init_wan_sram_congestion' "$AIROHA_PATCH_DIR/947-net-airoha-initialize-wan-sram-congestion.patch" || die "AN7581 WAN SRAM congestion helper missing"
grep -Fq 'NFPROTO_BRIDGE' "$AIROHA_PATCH_DIR/951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch" || die "Bridge fastpath hop-limit guard missing"
grep -Fq 'rule->is_bridge' "$AIROHA_PATCH_DIR/951-02-net-airoha-preserve-bridge-ttl.patch" || die "PPE bridge TTL guard missing"
grep -Fq 'dma_wmb();' "$AIROHA_PATCH_DIR/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch" || die "NPU mailbox DMA write barrier missing"
grep -Fq 'dma_rmb();' "$AIROHA_PATCH_DIR/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch" || die "NPU mailbox DMA read barrier missing"
grep -Fq 'airoha_qdma_debugfs_status_show' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "Dual-QDMA status debugfs implementation missing"
grep -Fq 'airoha_qdma_debugfs_rings_show' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "Per-ring QDMA telemetry implementation missing"
grep -Eq '^\+[[:space:]]*u64 hfwd_buf_bytes;' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "QDMA forwarding buffer byte field missing from telemetry patch"
grep -Eq '^\+[[:space:]]*u64 hfwd_desc_bytes;' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "QDMA forwarding descriptor byte field missing from telemetry patch"
grep -Eq '^\+[[:space:]]*struct dentry \*qdma_debugfs_dir;' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "QDMA debugfs directory field missing from telemetry patch"
grep -Fq 'atomic64_inc(&q->rx_desc_done);' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "RX descriptor completion accounting hook missing"
grep -Fq 'atomic64_inc(&q->rx_data_packets);' "$AIROHA_PATCH_DIR/996-net-airoha-export-dual-qdma-runtime-telemetry.patch" || die "RX data packet accounting hook missing"
grep -Fq 'atomic64_inc(&q->rx_drop_desc);' "$AIROHA_PATCH_DIR/996-z-net-airoha-count-rx-drop-descriptors.patch" || die "RX descriptor drop accounting follow-up missing"
readonly AIROHA_FLOW_PRIORITY_BASE_PATCH="$PWD/target/linux/generic/pending-6.18/708-netfilter-flowtable-carry-a-priority-into-the-offload.patch"
[ -s "$AIROHA_FLOW_PRIORITY_BASE_PATCH" ] || die "Required generic flowtable priority foundation patch 708 is missing"
grep -Fq 'flow->priority = nft_flow_offload_priority(pkt);' "$AIROHA_FLOW_PRIORITY_BASE_PATCH" || die "Generic flowtable stable-priority capture API changed"
grep -Fq 'entry->id = FLOW_ACTION_PRIORITY;' "$AIROHA_FLOW_PRIORITY_BASE_PATCH" || die "Generic flowtable priority action support missing"
grep -Fq 'flow->priority_valid = !!flow->priority;' "$AIROHA_PATCH_DIR/997-netfilter-carry-skb-priority-through-flowtable.patch" || die "Flowtable retained-priority validity marker missing"
grep -Fq 'flow_rule->rule->priority = flow->priority;' "$AIROHA_PATCH_DIR/997-netfilter-carry-skb-priority-through-flowtable.patch" || die "Flow priority propagation into hardware rules missing"
grep -Fq 'include/net/skb_qos_priority.h' "$AIROHA_PATCH_DIR/997-netfilter-carry-skb-priority-through-flowtable.patch" || die "Shared skb priority inline header missing"
grep -Fq 'skb_get_effective_qos_priority(skb)' "$AIROHA_PATCH_DIR/998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch" || die "CPU path does not use the shared skb priority interface"
grep -Fq '#include <net/skb_qos_priority.h>' "$AIROHA_PATCH_DIR/998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch" || die "CPU driver does not include the shared skb priority header"
grep -Fq 'rule->priority_valid' "$AIROHA_PATCH_DIR/998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch" || die "PPE flow priority consumption missing"
grep -Fq 'rt_tos2priority(dsfield)' "$AIROHA_PATCH_DIR/998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch" || die "PPE flowtable priority fallback to DS-field missing"
! grep -Fq 'return -EOPNOTSUPP' "$AIROHA_PATCH_DIR/998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch" || die "PPE flowtable must not reject flows solely because stable priority is absent"
grep -Fq 'PON PPE flow map: vid=%u pbit_mask=0x%02x gem=%u tcont=%u' "$AIROHA_LOCAL_PATCH_DIR/925-net-airoha-add-PON-PPE-offload-metadata.patch" || die "PON PPE active bearer mapping diagnostics missing"
grep -Fq 'for (pbit = 0; pbit < 8; pbit++)' "$AIROHA_LOCAL_PATCH_DIR/925-net-airoha-add-PON-PPE-offload-metadata.patch" || die "PON PPE must validate all eight P-bits before hardware offload"
grep -Fq 'REG_PPE_MTU(i, index)' "$AIROHA_PATCH_DIR/934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch" || die "All-PPE MTU update patch missing"
grep -Fq 'REG_UPDMEM_DATA(i)' "$AIROHA_PATCH_DIR/934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch" || die "All-PPE UPDMEM update patch missing"
grep -Fq 'AIROHA_FOE_STATE_BIND' "$AIROHA_PATCH_DIR/935-net-airoha-reset-cached-state-before-rebinding-flow.patch" || die "PPE flow rebind state repair missing"
grep -Fq 'ID_EN7581' "$AIROHA_PATCH_DIR/999-mt7530-trap-frames-to-conduit.patch" || die "MT7530 EN7581 conduit trap patch missing"
grep -Fq 'AIROHA_PPE_SMAC_ID_FIRST' "$AIROHA_SMAC_PATCH" || die "Dynamic IPv6 SMAC slot allocator missing"
grep -Fq 'AIROHA_PPE_SMAC_ID_LAST' "$AIROHA_SMAC_PATCH" || die "Dynamic IPv6 SMAC slot upper bound missing"
grep -Fq 'airoha_ppe_init_upd_mem_id' "$AIROHA_SMAC_PATCH" || die "Indexed all-PPE UPDMEM writer missing"
grep -Fq 'airoha_ppe_smac_get' "$AIROHA_SMAC_PATCH" || die "Per-egress SMAC allocator missing"
grep -Fq 'airoha_ppe_smac_put' "$AIROHA_SMAC_PATCH" || die "Per-egress SMAC release path missing"
grep -Fq 'airoha_ppe_smac_cleanup' "$AIROHA_SMAC_PATCH" || die "PPE teardown SMAC cleanup missing"
grep -Fq 'return -ENOSPC' "$AIROHA_SMAC_PATCH" || die "SMAC pool exhaustion must fail closed"
grep -Fq 'airoha_ppe_smac_get(eth, egress_dev, data.eth.h_source' "$AIROHA_SMAC_PATCH" || die "IPv6 SMAC allocator must use the resolved GDM egress and flow source MAC"
! grep -Fq 'egress_dev = netdev_priv(odev);' "$AIROHA_SMAC_PATCH" || die "IPv6 SMAC allocator must not treat a PPPoE/VLAN netdev private area as a GDM device"
readonly XG040MD_NETWORK_POLICY="$GITHUB_WORKSPACE/files/etc/uci-defaults/99-xg040md-network-policy"
[ -s "$XG040MD_NETWORK_POLICY" ] || die "XG-040G-MD network policy is missing"
grep -Fxq "set firewall.@defaults[0].flow_offloading='1'" "$XG040MD_NETWORK_POLICY" || die "Software flow offload must be enabled"
grep -Fxq "set firewall.@defaults[0].flow_offloading_hw='1'" "$XG040MD_NETWORK_POLICY" || die "AN7581 PPE hardware flow offload must be enabled"
grep -Fxq "set firewall.@defaults[0].fullcone='0'" "$XG040MD_NETWORK_POLICY" || die "FullCone NAT must remain disabled"
grep -Fxq "set network.globals.packet_steering='0'" "$XG040MD_NETWORK_POLICY" || die "Packet steering must remain disabled"
readonly FW4_OFFLOAD_CHECK_SCRIPT="$GITHUB_WORKSPACE/files/usr/sbin/fw4-offload-check.sh"
readonly FW4_OFFLOAD_HOTPLUG="$GITHUB_WORKSPACE/files/etc/hotplug.d/iface/99-fw4-offload-check"
[ -x "$FW4_OFFLOAD_CHECK_SCRIPT" ] || die "PPPoE flowtable recovery script must be executable"
[ -x "$FW4_OFFLOAD_HOTPLUG" ] || die "PPPoE flowtable hotplug hook must be executable"
grep -Fq 'nft list flowtable inet fw4 ft' "$FW4_OFFLOAD_CHECK_SCRIPT" || die "PPPoE recovery script must inspect flowtable ft"
grep -Fq 'flags[[:space:]]+offload' "$FW4_OFFLOAD_CHECK_SCRIPT" || die "PPPoE recovery script must verify hardware offload flags"
grep -Fq 'ifupdate' "$FW4_OFFLOAD_HOTPLUG" || die "PPPoE hotplug hook must handle ifupdate events"
grep -Fq 'ubus call "network.interface.$iface" status' "$FW4_OFFLOAD_CHECK_SCRIPT" || die "PPPoE checker must call the network.interface.wan ubus object"
! grep -Fq 'ubus call network.interface "$iface" status' "$FW4_OFFLOAD_CHECK_SCRIPT" || die "PPPoE checker contains the invalid ubus object/method form"
sh -n "$FW4_OFFLOAD_CHECK_SCRIPT" || die "PPPoE flowtable recovery script has invalid POSIX shell syntax"
readonly AIROHA_GDM_DEBUGFS_PATCH="$AIROHA_PATCH_DIR/996-zz-net-airoha-export-read-only-gdm-port-map.patch"
grep -Fq "airoha_ppe_debugfs_gdm_ports_show" "$AIROHA_GDM_DEBUGFS_PATCH" || die "Read-only GDM port mapping debugfs implementation missing"
grep -Fq 'debugfs_create_file("gdm_ports", 0444' "$AIROHA_GDM_DEBUGFS_PATCH" || die "GDM port mapping debugfs must be read-only"
grep -Fq 'smp_load_acquire(&eth->ports[i])' "$AIROHA_GDM_DEBUGFS_PATCH" || die "GDM debugfs port pointer must use acquire semantics"
grep -Fq 'smp_store_release(&eth->ports[p], port)' "$AIROHA_GDM_DEBUGFS_PATCH" || die "GDM port registration must publish initialized state safely"
python3 - "$AIROHA_SMAC_PATCH" <<'PY'
from pathlib import Path
import sys
text = Path(sys.argv[1]).read_text()
count = text.count("airoha_ppe_smac_put(eth, e->smac_entry);")
if count != 2:
    raise SystemExit(f"expected release on failed commit and explicit flow destroy; found {count}")
print("[OK] Per-egress SMAC reference release paths are present.")
PY
echo "[OK] Added selected AN7581 multi-PPE MTU/UPDMEM, flow rebind and MT7530 conduit fixes."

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
# The local LuCI package must be the sole indexed provider, and every declared
# runtime dependency must exist in the package metadata generated from active feeds.
relay_count="$(grep -Fxc "Package: luci-app-pppoe-relay" tmp/.packageinfo || true)"
[ "$relay_count" -eq 1 ] || die "Expected exactly one luci-app-pppoe-relay package record, found $relay_count"
for p in luci-compat rp-pppoe-common rp-pppoe-relay ppp; do
  grep -qx "Package: $p" tmp/.packageinfo || die "PPPoE Relay runtime dependency is missing from package index: $p"
done
echo "[OK] Local PPPoE Relay override and complete runtime dependency chain are indexed."
echo "[OK] $PKG_NAME package metadata available; proxy repositories not cloned."
