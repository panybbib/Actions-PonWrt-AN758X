#!/usr/bin/env bash
# Stage kenzok8's UnblockNeteaseMusic server package and LuCI application.
# The source commit is pinned so all firmware branches build identical package sources.
set -Eeuo pipefail

readonly SOURCE_REPO="https://github.com/kenzok8/openwrt-packages.git"
readonly SOURCE_COMMIT="14ce7c68f8576329f9fa41ea9288a0f03bfdbf45"
readonly SOURCE_DIR="$PWD/tmp/kenzok8-openwrt-packages-unblockneteasemusic"
readonly PACKAGE_DIR="$PWD/package/custom"
readonly SERVER_NAME="UnblockNeteaseMusic"
readonly LUCI_NAME="luci-app-unblockneteasemusic"
readonly SERVER_SOURCE="$SOURCE_DIR/$SERVER_NAME"
readonly LUCI_SOURCE="$SOURCE_DIR/$LUCI_NAME"
readonly SERVER_DEST="$PACKAGE_DIR/$SERVER_NAME"
readonly LUCI_DEST="$PACKAGE_DIR/$LUCI_NAME"

die() {
  echo "::error::[UnblockNeteaseMusic] $*" >&2
  exit 1
}

[ -f "$PWD/include/toplevel.mk" ] || die "must run from the OpenWrt source root"
command -v git >/dev/null 2>&1 || die "git is required"
mkdir -p "$PWD/tmp" "$PACKAGE_DIR"
rm -rf "$SOURCE_DIR"

echo "[UnblockNeteaseMusic] Fetching kenzok8 source at $SOURCE_COMMIT ..."
git init -q "$SOURCE_DIR"
git -C "$SOURCE_DIR" remote add origin "$SOURCE_REPO"
git -C "$SOURCE_DIR" fetch --quiet --depth=1 --filter=blob:none origin "$SOURCE_COMMIT"
git -C "$SOURCE_DIR" sparse-checkout init --cone
git -C "$SOURCE_DIR" sparse-checkout set "$SERVER_NAME" "$LUCI_NAME"
git -C "$SOURCE_DIR" checkout --quiet --detach FETCH_HEAD

actual_commit="$(git -C "$SOURCE_DIR" rev-parse HEAD)"
[ "$actual_commit" = "$SOURCE_COMMIT" ] || die "source revision mismatch: expected $SOURCE_COMMIT, got $actual_commit"

[ -f "$SERVER_SOURCE/Makefile" ] || die "$SERVER_NAME/Makefile is missing"
grep -q '^PKG_NAME:=UnblockNeteaseMusic$' "$SERVER_SOURCE/Makefile" \
  || die "server package name does not match UnblockNeteaseMusic"
grep -q '^  DEPENDS:=+node$' "$SERVER_SOURCE/Makefile" \
  || die "unexpected server package runtime dependency"

[ -f "$LUCI_SOURCE/Makefile" ] || die "$LUCI_NAME/Makefile is missing"
grep -q '^PKG_NAME:=luci-app-unblockneteasemusic$' "$LUCI_SOURCE/Makefile" \
  || die "LuCI package name does not match luci-app-unblockneteasemusic"
grep -q '^LUCI_DEPENDS:=+dnsmasq-full +ipset +node' "$LUCI_SOURCE/Makefile" \
  || die "unexpected LuCI runtime dependencies"
[ -f "$LUCI_SOURCE/root/etc/init.d/unblockneteasemusic" ] \
  || die "LuCI init script is missing"
[ -f "$LUCI_SOURCE/root/usr/share/unblockneteasemusic/update.sh" ] \
  || die "LuCI Core update script is missing"

# Keep the server package and LuCI frontend as independent OpenWrt packages,
# matching upstream's design. The LuCI app downloads its precompiled Core at runtime.
rm -rf "$SERVER_DEST" "$LUCI_DEST"
cp -a "$SERVER_SOURCE" "$SERVER_DEST"
cp -a "$LUCI_SOURCE" "$LUCI_DEST"

[ -f "$SERVER_DEST/Makefile" ] || die "server package was not staged"
[ -f "$LUCI_DEST/Makefile" ] || die "LuCI package was not staged"
# Legacy Lua CBI/controller packages need the compatibility layer on ucode-based LuCI.
# Keep older LuCI trees working when luci-compat is not part of the feed.
if [ -f "$PWD/feeds/luci/luci-compat/Makefile" ]; then
  grep -q '^LUCI_DEPENDS:=.*+luci-compat' "$LUCI_DEST/Makefile" || \
    sed -i 's/^LUCI_DEPENDS:=/LUCI_DEPENDS:=+luci-compat /' "$LUCI_DEST/Makefile"
fi

grep -q '^PKG_VERSION:=0.29.0$' "$SERVER_DEST/Makefile" \
  || die "unexpected UnblockNeteaseMusic server package version"
grep -q '^PKG_VERSION:=2.15$' "$LUCI_DEST/Makefile" \
  || die "unexpected LuCI package version"

rm -rf "$SOURCE_DIR"
echo "[UnblockNeteaseMusic] Staged $SERVER_NAME and $LUCI_NAME"
echo "[UnblockNeteaseMusic] Source commit: $SOURCE_COMMIT"
