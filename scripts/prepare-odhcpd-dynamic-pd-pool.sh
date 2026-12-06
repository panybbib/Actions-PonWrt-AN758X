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
  || die "odhcpd source pin differs from the reviewed source version; review the patch before rebasing"
[ -s "$PATCH_SOURCE" ] || die "DHCPv6 delegated-prefix pool patch is missing"

mkdir -p "$PATCH_DIR"
if [ -e "$PATCH_TARGET" ]; then
  cmp -s "$PATCH_SOURCE" "$PATCH_TARGET" || die "Conflicting odhcpd PD patch already exists"
else
  cp "$PATCH_SOURCE" "$PATCH_TARGET"
fi

grep -Fq 'dhcpv6_ia_update_pd_pool' "$PATCH_TARGET" || die "odhcpd PD pool update hook missing"
grep -Fq 'pd_source' "$PATCH_TARGET" || die "odhcpd PD source option missing"
grep -Fq 'IFACE_ATTR_PREFIX' "$PATCH_TARGET" || die "netifd delegated-prefix parser missing"
grep -Fq 'c->pd_source' "$PATCH_TARGET" || die "netifd PD-source event subscription guard missing"
grep -Fq 'Apply delegated prefixes after odhcpd_reload() has rebuilt interfaces.' "$PATCH_TARGET" \
  || die "PD pool refresh hook is missing from the ubus dump callback"
grep -Fq 'update_pd_pool(iface, prefixes);' "$PATCH_TARGET" \
  || die "ubus dump callback does not update the delegated-prefix pool"
echo "[OK] Staged the pinned odhcpd DHCPv6-PD pool patch."
