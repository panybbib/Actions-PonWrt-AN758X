#!/usr/bin/env bash
# XG-040G-MD / AN7581: only fetch the NPU status UI; not the kernel NPU/PPE driver.
set -Eeuo pipefail
source "$GITHUB_WORKSPACE/upstream.lock"
readonly PKG_NAME="luci-app-airoha-npu"
readonly PKG_DIR="$PWD/package/custom/$PKG_NAME"
readonly PKG_REPO="$AIROHA_NPU_UI_REPO"
readonly PKG_COMMIT="$AIROHA_NPU_UI_COMMIT"
die() { echo "::error::$*" >&2; exit 1; }
[ -f include/toplevel.mk ] || die "Run from PonWrt source root"

# Backport the missing Airoha RX_NO_CPU_DSCP interrupt handling.
# The pinned upstream already carries patch 182 (RX ring sizing); this adds
# only the independent NAPI/IRQ wake-up fix and deliberately excludes the
# experimental RX hardware-stall recovery work item.
readonly AIROHA_KERNEL_CONFIG="$PWD/target/linux/airoha/an7581/config-6.18"
[ -f "$AIROHA_KERNEL_CONFIG" ] || die "Missing AN7581 Linux kernel config fragment: $AIROHA_KERNEL_CONFIG"

# NET_AIROHA_FLOW_STATS is a native Linux Kconfig symbol. This source snapshot
# does not expose a matching top-level KERNEL_NET_AIROHA_FLOW_STATS option,
# so enable it in the target kernel fragment rather than the root OpenWrt .config.
flow_stats_entries="$(awk '/^(CONFIG_NET_AIROHA_FLOW_STATS=.*|# CONFIG_NET_AIROHA_FLOW_STATS is not set)$/ { n++ } END { print n+0 }' "$AIROHA_KERNEL_CONFIG")"
[ "$flow_stats_entries" -eq 1 ] || die "Expected exactly one NET_AIROHA_FLOW_STATS entry in $AIROHA_KERNEL_CONFIG; found $flow_stats_entries"
if grep -Fxq 'CONFIG_NET_AIROHA_FLOW_STATS=y' "$AIROHA_KERNEL_CONFIG"; then
  echo "[OK] NET_AIROHA_FLOW_STATS is already enabled in the AN7581 kernel config"
else
  sed -i -E 's/^# CONFIG_NET_AIROHA_FLOW_STATS is not set$/CONFIG_NET_AIROHA_FLOW_STATS=y/; s/^CONFIG_NET_AIROHA_FLOW_STATS=.*/CONFIG_NET_AIROHA_FLOW_STATS=y/' "$AIROHA_KERNEL_CONFIG"
  grep -Fxq 'CONFIG_NET_AIROHA_FLOW_STATS=y' "$AIROHA_KERNEL_CONFIG" || die "Failed to enable NET_AIROHA_FLOW_STATS in $AIROHA_KERNEL_CONFIG"
  echo "[OK] Enabled NET_AIROHA_FLOW_STATS in the AN7581 kernel config"
fi

readonly AIROHA_PATCH_DIR="$PWD/target/linux/airoha/patches-6.18"
readonly AIROHA_RX_PATCH="$GITHUB_WORKSPACE/patches/181-v7.4-net-airoha-handle-RX_NO_CPU_DSCP-interrupt.patch"
readonly AIROHA_RING_PATCH="$AIROHA_PATCH_DIR/182-v7.4-net-airoha-grow-the-small-RX-rings.patch"
[ -d "$AIROHA_PATCH_DIR" ] || die "Missing Airoha 6.18 kernel patch directory"
[ -f "$AIROHA_RING_PATCH" ] || die "Pinned upstream RX ring-size backport (patch 182) is missing; review upstream.lock before proceeding"
[ -s "$AIROHA_RX_PATCH" ] || die "Airoha RX_NO_CPU_DSCP backport file missing"
if grep -Rqs 'RX_NO_CPU_DSCP_INT_RX1_MASK' "$AIROHA_PATCH_DIR"; then
  echo "[OK] RX_NO_CPU_DSCP interrupt handling already exists in the 6.18 patch stack"
else
  cp "$AIROHA_RX_PATCH" "$AIROHA_PATCH_DIR/181-v7.4-net-airoha-handle-RX_NO_CPU_DSCP-interrupt.patch"
  echo "[OK] Added RX_NO_CPU_DSCP interrupt handling before RX ring sizing patch 182"
fi
[[ "$PKG_COMMIT" =~ ^[0-9a-f]{40}$ ]] || die "Invalid NPU UI commit pin"
mkdir -p "$(dirname "$PKG_DIR")"
rm -rf "$PKG_DIR"
git clone --no-checkout --filter=blob:none "$PKG_REPO" "$PKG_DIR"
git -C "$PKG_DIR" fetch --depth=1 origin "$PKG_COMMIT"
git -C "$PKG_DIR" checkout --detach FETCH_HEAD
[ -f "$PKG_DIR/Makefile" ] || die "$PKG_NAME Makefile missing"
grep -q 'LUCI_TITLE' "$PKG_DIR/Makefile" || die "Not a LuCI package"

# Register package/custom as a local feed; otherwise Kconfig cannot see the package.
CUSTOM_FEED_LINE="src-link custom $PWD/package/custom"
if grep -qE '^src-link[[:space:]]+custom[[:space:]]+' feeds.conf.default; then
  grep -qxF "$CUSTOM_FEED_LINE" feeds.conf.default || die "A different custom feed path is already configured"
else
  printf '%s\n' "$CUSTOM_FEED_LINE" >> feeds.conf.default
fi

./scripts/feeds update custom
./scripts/feeds install -p custom "$PKG_NAME"

rm -f tmp/.packageinfo tmp/.targetinfo
rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
rm -f tmp/.config-package.in tmp/.config-target.in
make -s prepare-tmpinfo OPENWRT_BUILD=
[ -s tmp/.packageinfo ] || die "tmp/.packageinfo missing"
grep -qx "Package: $PKG_NAME" tmp/.packageinfo || { grep -n -A8 -B2 "$PKG_NAME" tmp/.packageinfo || true; die "$PKG_NAME not indexed"; }
echo "[OK] $PKG_NAME package metadata available; proxy repositories not cloned."
