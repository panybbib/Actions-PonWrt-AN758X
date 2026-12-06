#!/usr/bin/env bash
# Pin the ZeroTier LuCI application and daemon independently.
# Run from the OpenWrt/PonWrt source root after "feeds update/install -a".
set -Eeuo pipefail

source "${GITHUB_WORKSPACE:?}/upstream.lock"

die() { echo "::error::$*" >&2; exit 1; }

[ -f include/toplevel.mk ] || die "Run from the OpenWrt/PonWrt source root"
[ -d feeds/luci/applications ] || die "LuCI feed applications directory is missing"
[ -d feeds/packages/net/zerotier ] || die "packages feed zerotier directory is missing"

[[ "${LUCI_ZEROTIER_COMMIT:-}" =~ ^[0-9a-f]{40}$ ]] || die "Invalid LUCI_ZEROTIER_COMMIT"
[[ "${ZEROTIER_COMMIT:-}" =~ ^[0-9a-f]{40}$ ]] || die "Invalid ZEROTIER_COMMIT"
[[ "${ZEROTIER_SHA256:-}" =~ ^[0-9a-f]{64}$ ]] || die "Invalid ZEROTIER_SHA256"
[ "${LUCI_ZEROTIER_TAG:-}" = "v1.2.4" ] || die "Unexpected luci-app-zerotier tag"
[ "${ZEROTIER_VERSION:-}" = "1.14.2" ] || die "Unexpected ZeroTier version"

# Resolve the immutable version tag to the commit recorded in upstream.lock.
readonly ZEROTIER_REPO="https://github.com/zerotier/ZeroTierOne"
resolved_zerotier_commit="$(git ls-remote "$ZEROTIER_REPO" "refs/tags/$ZEROTIER_VERSION" | awk 'NR == 1 { print $1 }')"
[ "$resolved_zerotier_commit" = "$ZEROTIER_COMMIT" ] || die "ZeroTier tag/commit mismatch: expected $ZEROTIER_COMMIT, got ${resolved_zerotier_commit:-<missing>}"

# Replace the feed-provided LuCI package with the reviewed, immutable upstream
# commit. The package/feeds/luci symlink created by feeds install continues to
# point at this same directory.
readonly LUCI_DIR="$PWD/feeds/luci/applications/luci-app-zerotier"
rm -rf "$LUCI_DIR"
git clone --no-checkout --filter=blob:none "$LUCI_ZEROTIER_REPO" "$LUCI_DIR"
git -C "$LUCI_DIR" fetch --depth=1 origin "$LUCI_ZEROTIER_COMMIT"
git -C "$LUCI_DIR" checkout --detach FETCH_HEAD
actual_luci_commit="$(git -C "$LUCI_DIR" rev-parse HEAD)"
[ "$actual_luci_commit" = "$LUCI_ZEROTIER_COMMIT" ] || die "LuCI ZeroTier source commit mismatch"
grep -Fxq 'PKG_VERSION:=1.2.4' "$LUCI_DIR/Makefile" || die "Unexpected upstream LuCI package version"
grep -Fq 'LUCI_DEPENDS:=+zerotier' "$LUCI_DIR/Makefile" || die "LuCI package must depend on the zerotier daemon"
grep -Fq 'include $(TOPDIR)/feeds/luci/luci.mk' "$LUCI_DIR/Makefile" || die "LuCI package is not using the active LuCI feed"

# PonWrt is not identified as ImmortalWrt by the upstream feature detector.
# Advertise the per-network enabled option because this branch's init script implements it.
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-app-zerotier.py" "$LUCI_DIR"

# Preserve the ZeroTier identity/config directory across restarts and ensure
# all nftables include files exist even when optional firewall features are off.
python3 "$GITHUB_WORKSPACE/scripts/patch-zerotier-runtime.py" \
  "$PWD/feeds/packages/net/zerotier/files/etc/init.d/zerotier" \
  "$PWD/feeds/packages/net/zerotier/files/usr/bin/zerotier-fw4"

# Keep the existing OpenWrt package recipe and its toolchain integration, but
# pin the daemon source version/hash. The 1.14.2 source is BSL 1.1 licensed.
readonly ZT_MAKEFILE="$PWD/feeds/packages/net/zerotier/Makefile"
[ -f "$ZT_MAKEFILE" ] || die "ZeroTier feed Makefile is missing"

set_make_var() {
  local key="$1" value="$2" count
  count="$(grep -c "^${key}:=" "$ZT_MAKEFILE" || true)"
  [ "$count" -eq 1 ] || die "Expected exactly one ${key} in $ZT_MAKEFILE; found $count"
  sed -i -E "s|^${key}:=.*|${key}:=${value}|" "$ZT_MAKEFILE"
}

set_make_var PKG_VERSION "$ZEROTIER_VERSION"
set_make_var PKG_RELEASE "1"
set_make_var PKG_HASH "$ZEROTIER_SHA256"
set_make_var PKG_LICENSE "BSL 1.1"

grep -Fq 'PKG_SOURCE:=$(PKG_NAME)-$(PKG_VERSION).tar.gz' "$ZT_MAKEFILE" || die "Unexpected ZeroTier source archive naming"
grep -Fq 'PKG_SOURCE_URL:=https://codeload.github.com/zerotier/ZeroTierOne/tar.gz/$(PKG_VERSION)?' "$ZT_MAKEFILE" || die "Unexpected ZeroTier source URL"
grep -Fq 'PKG_BUILD_DIR:=$(BUILD_DIR)/ZeroTierOne-$(PKG_VERSION)' "$ZT_MAKEFILE" || die "Unexpected ZeroTier build directory"

# This firmware target is AArch64 (Cortex-A53), not 32-bit ARM Cortex-A7.
# The packages-feed 0003 patch is specifically for arm_cortex-a7-neon and its
# ZeroTier 1.14.2 hunk no longer matches the pinned source. AArch64 GCC already
# defines __ARM_NEON for this target, so the original NEON autodetection works;
# skip only this ARMv7-specific patch and retain the other ZeroTier patches.
readonly ZT_ARMV7_PATCH="$PWD/feeds/packages/net/zerotier/patches/0003-fix-compilation-for-arm_cortex-a7-neon.patch"
if [ -f "$ZT_ARMV7_PATCH" ]; then
  rm -f "$ZT_ARMV7_PATCH"
  echo "[OK] Skipped ARMv7-only NEON patch for AArch64 Cortex-A53 target"
fi

# The current packages feed carries a miniupnpc 2.2.8 compatibility patch
# written against 1.16.x formatting. Backport the same API-version guard using
# the exact 1.14.2 source context so the patch applies instead of failing later.
readonly ZT_PATCH="$PWD/feeds/packages/net/zerotier/patches/0006-add-support-for-miniupnpc-2.2.8.patch"
[ -f "$ZT_PATCH" ] || die "Expected miniupnpc 2.2.8 patch is missing from the packages feed"
cp "$GITHUB_WORKSPACE/patches/zerotier/0006-add-support-for-miniupnpc-2.2.8.patch" "$ZT_PATCH"
grep -Fq 'MINIUPNPC_API_VERSION < 18' "$ZT_PATCH" || die "miniupnpc API compatibility guard missing"
grep -Fq 'lanaddr,sizeof(lanaddr),NULL,0' "$ZT_PATCH" || die "miniupnpc 2.2.8 call signature missing"

[ -e package/feeds/luci/luci-app-zerotier ] || ./scripts/feeds install -p luci luci-app-zerotier
[ -e package/feeds/packages/zerotier ] || ./scripts/feeds install -p packages zerotier

echo "[OK] luci-app-zerotier ${LUCI_ZEROTIER_TAG} (${actual_luci_commit}) installed"
echo "[OK] ZeroTier ${ZEROTIER_VERSION} pinned; source SHA256=${ZEROTIER_SHA256}"
echo "[OK] miniupnpc 2.2.8 compatibility patch backported for ZeroTier 1.14.2"
