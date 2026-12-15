#!/usr/bin/env bash
set -Eeuo pipefail

die() { echo "::error::$*" >&2; exit 1; }
[ -f include/toplevel.mk ] || die "Run from ImmortalWrt source root"

readonly ODHCPD_DIR="$PWD/package/network/services/odhcpd"
readonly PATCH_SOURCE="$GITHUB_WORKSPACE/patches/odhcpd/100-dhcpv6-use-netifd-delegated-prefix-pool.patch"
readonly PATCH_DIR="$ODHCPD_DIR/patches"
readonly PATCH_TARGET="$PATCH_DIR/100-dhcpv6-use-netifd-delegated-prefix-pool.patch"
readonly EXPECTED_SOURCE_VERSION="4580970dabfb289de57fe5297c0be6f578bb30d2"

[ -f "$ODHCPD_DIR/Makefile" ] || die "ImmortalWrt odhcpd package Makefile is missing"
grep -Fqx "PKG_SOURCE_VERSION:=$EXPECTED_SOURCE_VERSION" "$ODHCPD_DIR/Makefile" \
  || die "odhcpd source pin differs from the reviewed source version"
[ -s "$PATCH_SOURCE" ] || die "DHCPv6 delegated-prefix pool patch is missing"

python3 "$GITHUB_WORKSPACE/scripts/check-odhcpd-pd-patch.py" "$PATCH_SOURCE"
mkdir -p "$PATCH_DIR"
if [ -e "$PATCH_TARGET" ]; then
  cmp -s "$PATCH_SOURCE" "$PATCH_TARGET" || die "Conflicting odhcpd PD patch already exists"
else
  cp "$PATCH_SOURCE" "$PATCH_TARGET"
fi

echo "[OK] Staged the six-file odhcpd DHCPv6-PD patch for the pinned source."
