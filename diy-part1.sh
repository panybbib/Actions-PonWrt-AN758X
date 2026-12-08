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

# Pin the generated APK distfeeds.list to the six supported Vsean feeds.
python3 "$GITHUB_WORKSPACE/scripts/patch-distfeeds-list.py" --source "$PWD"

# Replace the stock LuCI AdGuard Home package with the pinned kenzok8 source.
bash "$GITHUB_WORKSPACE/scripts/replace-luci-app-adguardhome.sh"

# Avoid treating iptables-nft compatibility rules as legacy iptables rules in LuCI.
python3 "$GITHUB_WORKSPACE/scripts/patch-luci-nftables-legacy-detection.py" --source "$PWD"

# NET_AIROHA_FLOW_STATS is a native Linux Kconfig symbol. This source snapshot
# does not expose a matching top-level KERNEL_NET_AIROHA_FLOW_STATS option,
# so enable it in the target kernel fragment rather than the root OpenWrt .config.
readonly AIROHA_KERNEL_CONFIG="$PWD/target/linux/airoha/an7581/config-6.18"
[ -f "$AIROHA_KERNEL_CONFIG" ] || die "Missing AN7581 Linux kernel config fragment: $AIROHA_KERNEL_CONFIG"
flow_stats_entries="$(awk '/^(CONFIG_NET_AIROHA_FLOW_STATS=.*|# CONFIG_NET_AIROHA_FLOW_STATS is not set)$/ { n++ } END { print n+0 }' "$AIROHA_KERNEL_CONFIG")"
[ "$flow_stats_entries" -eq 1 ] || die "Expected exactly one NET_AIROHA_FLOW_STATS entry in $AIROHA_KERNEL_CONFIG; found $flow_stats_entries"
if grep -Fxq 'CONFIG_NET_AIROHA_FLOW_STATS=y' "$AIROHA_KERNEL_CONFIG"; then
  echo "[OK] NET_AIROHA_FLOW_STATS is already enabled in the AN7581 kernel config"
else
  sed -i -E 's/^# CONFIG_NET_AIROHA_FLOW_STATS is not set$/CONFIG_NET_AIROHA_FLOW_STATS=y/; s/^CONFIG_NET_AIROHA_FLOW_STATS=.*/CONFIG_NET_AIROHA_FLOW_STATS=y/' "$AIROHA_KERNEL_CONFIG"
  grep -Fxq 'CONFIG_NET_AIROHA_FLOW_STATS=y' "$AIROHA_KERNEL_CONFIG" || die "Failed to enable NET_AIROHA_FLOW_STATS in $AIROHA_KERNEL_CONFIG"
  echo "[OK] Enabled NET_AIROHA_FLOW_STATS in the AN7581 kernel config"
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
# The pinned PonWrt source carries commit e84b89f17a12; do not inject the
# later-withdrawn RX_NO_CPU_DSCP interrupt patch.
readonly AIROHA_PATCH_DIR="$PWD/target/linux/airoha/patches-6.18"
readonly AIROHA_RING_PATCH="$AIROHA_PATCH_DIR/182-v7.4-net-airoha-grow-the-small-RX-rings.patch"
[ -d "$AIROHA_PATCH_DIR" ] || die "Missing Airoha 6.18 kernel patch directory"
[ -f "$AIROHA_RING_PATCH" ] || die "Pinned upstream RX ring-size backport (patch 182) is missing; review upstream.lock before proceeding"
rm -f "$AIROHA_PATCH_DIR/181-v7.4-net-airoha-handle-RX_NO_CPU_DSCP-interrupt.patch"
grep -Fq 'From e84b89f17a12a7cfc526eb1c18ac02e8777e18c9 ' "$AIROHA_RING_PATCH" || die "Unexpected patch 182 revision; expected upstream commit e84b89f17a12"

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
# The package probes the AN7581 BSP sysfs backend, but the pinned PonWrt
# kernel does not provide that driver. Keep CPU/IFB shaping and remove only
# the unavailable BSP module dependency.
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

./scripts/feeds install -p custom "$PKG_NAME"
./scripts/feeds install -p custom luci-app-hqos

# Report the optional AN7581 BSP PPE driver source after all feeds have been installed.
# This may be supplied by a vendor/QWRT feed; do not mistake the generic airoha_eth
# driver for the private an7581_bsp_ppe sysfs ABI required by luci-app-hqos.
HQOS_BSP_PPE_SOURCES="$(grep -RIlE --include=Makefile --include='*.mk' '^[[:space:]]*define[[:space:]]+(KernelPackage/airoha-an7581-ppe|Package/kmod-airoha-an7581-ppe)./scripts/feeds install -p custom rtp2httpd
./scripts/feeds install -p custom luci-app-rtp2httpd
python3 "$GITHUB_WORKSPACE/scripts/fix-kconfig-recursive-deps.py" --source "$PWD"

# Register the repository-owned PPPoE Relay LuCI package as a dedicated local feed.
# This makes package metadata indexing point directly at the version-controlled source.
readonly PPP_RELAY_LOCAL="$GITHUB_WORKSPACE/package/local/luci-app-pppoe-relay"
readonly PPP_RELAY_FEED_LINE="src-link local $GITHUB_WORKSPACE/package/local"
[ -f "$PPP_RELAY_LOCAL/Makefile" ] || die "Local luci-app-pppoe-relay source is missing"
[ -f "$PWD/feeds/packages/net/rp-pppoe/Makefile" ] || die "rp-pppoe daemon package source is missing"
grep -Fq 'files/pppoe-relay.init $(1)/etc/init.d/pppoe-relay' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay no longer owns the expected init script"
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
[ ! -e "$PWD/package/feeds/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay" ] || die "Local LuCI package still contains the conflicting init script"
echo "[OK] Local PPPoE Relay package linked directly; rp-pppoe-relay remains the sole owner of /etc/init.d/pppoe-relay"

bash "$GITHUB_WORKSPACE/scripts/prepare-zerotier.sh"

rm -f tmp/.packageinfo tmp/.targetinfo
rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
rm -f tmp/.config-package.in tmp/.config-target.in
make -s prepare-tmpinfo OPENWRT_BUILD=
[ -s tmp/.packageinfo ] || die "tmp/.packageinfo missing"
for p in "$PKG_NAME" luci-app-hqos rtp2httpd luci-app-rtp2httpd luci-i18n-rtp2httpd-zh-cn \
  luci-i18n-airoha-npu-zh-cn \
  luci-app-pppoe-relay luci-i18n-pppoe-relay-zh-cn \
  openssh-sftp-server; do
  grep -qx "Package: $p" tmp/.packageinfo || { grep -n -A8 -B2 "$p" tmp/.packageinfo || true; die "$p not indexed"; }
done
echo "[OK] $PKG_NAME package metadata available; proxy repositories not cloned."
 package feeds target 2>/dev/null || true)"
if [[ -n "$HQOS_BSP_PPE_SOURCES" ]]; then
  echo "[OK] HQoS: found AN7581 BSP PPE package source:"
  printf '  %s\\n' "$HQOS_BSP_PPE_SOURCES"
else
  echo "::warning::HQoS: no AN7581 BSP PPE package source found in package/, feeds/ or target/; Airoha hardware backend will remain unavailable and CPU/IFB is the fallback."
fi
./scripts/feeds install -p custom rtp2httpd
./scripts/feeds install -p custom luci-app-rtp2httpd
python3 "$GITHUB_WORKSPACE/scripts/fix-kconfig-recursive-deps.py" --source "$PWD"

# Register the repository-owned PPPoE Relay LuCI package as a dedicated local feed.
# This makes package metadata indexing point directly at the version-controlled source.
readonly PPP_RELAY_LOCAL="$GITHUB_WORKSPACE/package/local/luci-app-pppoe-relay"
readonly PPP_RELAY_FEED_LINE="src-link local $GITHUB_WORKSPACE/package/local"
[ -f "$PPP_RELAY_LOCAL/Makefile" ] || die "Local luci-app-pppoe-relay source is missing"
[ -f "$PWD/feeds/packages/net/rp-pppoe/Makefile" ] || die "rp-pppoe daemon package source is missing"
grep -Fq 'files/pppoe-relay.init $(1)/etc/init.d/pppoe-relay' "$PWD/feeds/packages/net/rp-pppoe/Makefile" || die "rp-pppoe-relay no longer owns the expected init script"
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
[ ! -e "$PWD/package/feeds/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay" ] || die "Local LuCI package still contains the conflicting init script"
echo "[OK] Local PPPoE Relay package linked directly; rp-pppoe-relay remains the sole owner of /etc/init.d/pppoe-relay"

bash "$GITHUB_WORKSPACE/scripts/prepare-zerotier.sh"

rm -f tmp/.packageinfo tmp/.targetinfo
rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
rm -f tmp/.config-package.in tmp/.config-target.in
make -s prepare-tmpinfo OPENWRT_BUILD=
[ -s tmp/.packageinfo ] || die "tmp/.packageinfo missing"
for p in "$PKG_NAME" luci-app-hqos rtp2httpd luci-app-rtp2httpd luci-i18n-rtp2httpd-zh-cn \
  luci-i18n-airoha-npu-zh-cn \
  luci-app-pppoe-relay luci-i18n-pppoe-relay-zh-cn \
  openssh-sftp-server; do
  grep -qx "Package: $p" tmp/.packageinfo || { grep -n -A8 -B2 "$p" tmp/.packageinfo || true; die "$p not indexed"; }
done
echo "[OK] $PKG_NAME package metadata available; proxy repositories not cloned."
