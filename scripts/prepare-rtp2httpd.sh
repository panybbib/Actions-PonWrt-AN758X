#!/usr/bin/env bash
# Vendor reproducible rtp2httpd + LuCI UI packages from a pinned upstream commit.
set -Eeuo pipefail
: "${GITHUB_WORKSPACE:?GITHUB_WORKSPACE must point to this repository}"
source "$GITHUB_WORKSPACE/upstream.lock"
die() { echo "::error::$*" >&2; exit 1; }
[[ "${RTP2HTTPD_COMMIT:-}" =~ ^[0-9a-f]{40}$ ]] || die "Invalid RTP2HTTPD_COMMIT"
[ -f include/toplevel.mk ] || die "Run from the OpenWrt source root"

readonly SRC="$PWD/tmp/rtp2httpd-source"
readonly DEST="$PWD/package/custom"
rm -rf "$SRC" "$DEST/rtp2httpd" "$DEST/luci-app-rtp2httpd"
mkdir -p "$DEST"
git clone --filter=blob:none --no-checkout --depth=1 "$RTP2HTTPD_REPO" "$SRC"
git -C "$SRC" fetch --depth=1 origin "$RTP2HTTPD_COMMIT"
git -C "$SRC" sparse-checkout init --cone
git -C "$SRC" sparse-checkout set openwrt-support/rtp2httpd openwrt-support/luci-app-rtp2httpd
git -C "$SRC" checkout --detach FETCH_HEAD
actual_commit="$(git -C "$SRC" rev-parse HEAD)"
[ "$actual_commit" = "$RTP2HTTPD_COMMIT" ] || die "rtp2httpd source revision mismatch: expected $RTP2HTTPD_COMMIT, got $actual_commit"

for pkg in rtp2httpd luci-app-rtp2httpd; do
    src="$SRC/openwrt-support/$pkg"
    dst="$DEST/$pkg"
    [ -f "$src/Makefile.versioned" ] || die "Missing pinned Makefile.versioned for $pkg"
    rm -rf "$dst"
    cp -a "$src" "$dst"
    cp "$dst/Makefile.versioned" "$dst/Makefile"
    rm -f "$dst/Makefile.versioned"
    grep -Fq 'RELEASE_VERSION:=3.17.2' "$dst/Makefile" || die "Unexpected $pkg release version"
done

# Apply the AN7581 reference default for high-bitrate multicast IPTV.
# The package template keeps the instance disabled by default; this only
# seeds its UDP receive buffer when the user enables/configures rtp2httpd.
python3 - "$DEST/rtp2httpd/files/rtp2httpd.conf" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
desired = "\toption udp_rcvbuf_size '4194304'"
if desired not in text:
    anchor = "\toption respawn '1'\n"
    if text.count(anchor) != 1:
        raise SystemExit("rtp2httpd UCI template no longer has one respawn option anchor")
    text = text.replace(anchor, anchor + desired + "\n", 1)
    path.write_text(text, encoding="utf-8")
if desired not in path.read_text(encoding="utf-8"):
    raise SystemExit("failed to set the default 4 MiB rtp2httpd UDP receive buffer")
PY
grep -Fq "option udp_rcvbuf_size '4194304'" "$DEST/rtp2httpd/files/rtp2httpd.conf" || die "rtp2httpd UDP receive buffer default missing"

grep -Fq 'PKG_HASH:=ce866091321a0d69dff7e8f7dda5d68be94e901659ed7d2ff4896029c8200ee6' "$DEST/rtp2httpd/Makefile" || die "rtp2httpd source hash mismatch"
[ -s "$DEST/luci-app-rtp2httpd/po/zh_Hans/rtp2httpd.po" ] || die "Simplified Chinese rtp2httpd translation source is missing"
grep -Fq 'LUCI_DEPENDS:=+rtp2httpd' "$DEST/luci-app-rtp2httpd/Makefile" || die "LuCI package dependency mismatch"

echo "[OK] Pinned rtp2httpd v3.17.2, LuCI app and zh_Hans translation staged."
