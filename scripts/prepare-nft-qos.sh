#!/usr/bin/env bash
# Fetch the nft-qos backend and LuCI app into the existing custom local feed.
set -Eeuo pipefail
source "${GITHUB_WORKSPACE:?}/upstream.lock"
die() { echo "::error::$*" >&2; exit 1; }
[ -f include/toplevel.mk ] || die "Run from the OpenWrt/PonWrt source root"
[[ "${NFT_QOS_COMMIT:-}" =~ ^[0-9a-f]{40}$ ]] || die "Invalid NFT_QOS_COMMIT"
[ "${NFT_QOS_REPO:-}" = "https://github.com/rosywrt/nft-qos" ] || die "Unexpected nft-qos repository"
readonly CUSTOM_DIR="$PWD/package/custom"
readonly SRC_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nft-qos-src.XXXXXX")"
trap 'rm -rf "$SRC_DIR"' EXIT
git init "$SRC_DIR/repo" >/dev/null
git -C "$SRC_DIR/repo" remote add origin "$NFT_QOS_REPO"
git -C "$SRC_DIR/repo" fetch --depth=1 origin "$NFT_QOS_COMMIT"
git -C "$SRC_DIR/repo" checkout --detach FETCH_HEAD
actual_commit="$(git -C "$SRC_DIR/repo" rev-parse HEAD)"
[ "$actual_commit" = "$NFT_QOS_COMMIT" ] || die "nft-qos source commit mismatch"
[ -f "$SRC_DIR/repo/package/Makefile" ] || die "nft-qos backend Makefile missing"
[ -f "$SRC_DIR/repo/luci-app-nft-qos/Makefile" ] || die "luci-app-nft-qos Makefile missing"
grep -Fq 'DEPENDS:=+nftables +kmod-nft-netdev +kmod-nft-bridge' "$SRC_DIR/repo/package/Makefile" || die "nft-qos backend no longer declares nftables dependencies"
grep -Fq 'LUCI_DEPENDS:=+nft-qos' "$SRC_DIR/repo/luci-app-nft-qos/Makefile" || die "LuCI app dependency on nft-qos missing"
mkdir -p "$CUSTOM_DIR"
rm -rf "$CUSTOM_DIR/nft-qos" "$CUSTOM_DIR/luci-app-nft-qos"
cp -a "$SRC_DIR/repo/package" "$CUSTOM_DIR/nft-qos"
readonly QOS_CONFIG="$CUSTOM_DIR/nft-qos/files/nft-qos.config"
[ -f "$QOS_CONFIG" ] || die "nft-qos default config missing"
grep -Fq "option limit_enable '1'" "$QOS_CONFIG" || die "Unexpected nft-qos default rate-limit state"
sed -i "s/option limit_enable '1'/option limit_enable '0'/" "$QOS_CONFIG"
grep -Fq "option limit_enable '0'" "$QOS_CONFIG" || die "Failed to disable default rate limiting"
cp -a "$SRC_DIR/repo/luci-app-nft-qos" "$CUSTOM_DIR/luci-app-nft-qos"
# This package used a feed-relative include from the old feeds/luci tree.
# The package now lives under package/custom, so resolve current LuCI makefile
# directly through TOPDIR and retain legacy CBI runtime support.
sed -i 's|^include ../../luci.mk$|include $(TOPDIR)/feeds/luci/luci.mk|' "$CUSTOM_DIR/luci-app-nft-qos/Makefile"
sed -i 's|^LUCI_DEPENDS:=+nft-qos$|LUCI_DEPENDS:=+luci-compat +nft-qos|' "$CUSTOM_DIR/luci-app-nft-qos/Makefile"
grep -Fxq 'include $(TOPDIR)/feeds/luci/luci.mk' "$CUSTOM_DIR/luci-app-nft-qos/Makefile" || die "Failed to adapt LuCI makefile include"
grep -Fxq 'LUCI_DEPENDS:=+luci-compat +nft-qos' "$CUSTOM_DIR/luci-app-nft-qos/Makefile" || die "Failed to add luci-compat dependency"
echo "[OK] nft-qos backend and LuCI app staged from $actual_commit"
