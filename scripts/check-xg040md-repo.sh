#!/usr/bin/env bash
set -Eeuo pipefail
required_files=(
  ".github/workflows/build-ponwrt.yml" ".github/workflows/verify-xg040md.yml"
  "configs/nokia_xg-040g-md-ubi.config" "diy-part1.sh" "diy-part2.sh" "upstream.lock"
  "scripts/check-xg040md-config.sh" "scripts/check-xg040md-repo.sh" "scripts/patch-pon-dts.py"
  "scripts/patch-airoha-npu-dashboard.py" "scripts/patch-hqos-package.py"
  "scripts/prepare-zerotier.sh" "scripts/prepare-nft-qos.sh" "scripts/prepare-rtp2httpd.sh" "scripts/prepare-unblockneteasemusic.sh" "scripts/prepare-luci-app-pon-status.sh"
  "patches/xg-040g-md/README.md"
  "patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch"
  "patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch"
  "patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch" "patches/xg-040g-md/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch"
  "patches/zerotier/0006-add-support-for-miniupnpc-2.2.8.patch"
)
pon_patches=(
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
for f in "${required_files[@]}"; do
  [ -f "$f" ] || { echo "::error::Missing $f"; exit 1; }
done
for f in "${pon_patches[@]}"; do
  [ -s "patches/xg-040g-md/$f" ] || { echo "::error::Missing PON/EN7581 patch $f"; exit 1; }
done
[ ! -e "files/usr/sbin/xg040md-ppe-diagnostics.sh" ] || { echo "::error::Temporary PPE diagnostic snapshot utility must not ship in firmware"; exit 1; }
! grep -Fq 'airoha_ppe_debugfs_config_show' "patches/xg-040g-md/925-net-airoha-add-PON-PPE-offload-metadata.patch" || { echo "::error::Temporary PPE register-dump debugfs node must not remain"; exit 1; }

source upstream.lock
[ "$IMMORTALWRT_REPO" = "https://github.com/immortalwrt/immortalwrt" ]
[ "$IMMORTALWRT_BRANCH" = "master" ]
[ "$IMMORTALWRT_COMMIT" = "73bc086a62f951d96e5d7404f04c4d73e141cad2" ]
[ "$PON_DRIVERS_COMMIT" = "47ad31349807099cf84c8ca9fb1a3f10120ef9ee" ]
[ "$PON_USERSPACE_COMMIT" = "a903fcc80f4b89f9b9e59a02d3ba1fc5550819a5" ]
[ "$PON_STATUS_UI_REPO" = "https://github.com/naoki66/OpenWrt_ONU_CONFIG" ]
[ "$PON_STATUS_UI_BRANCH" = "main" ]
[ "$PON_STATUS_UI_COMMIT" = "3cb13560459f1d51136dac662baa1f399028b2b4" ]
[ "$PONWRT_REFERENCE_COMMIT" = "f6977f2947eb355b106470354feae3d14868fbdd" ]

bash -n diy-part1.sh diy-part2.sh scripts/check-xg040md-config.sh scripts/check-xg040md-repo.sh
bash -n scripts/prepare-zerotier.sh scripts/prepare-nft-qos.sh scripts/prepare-rtp2httpd.sh scripts/prepare-unblockneteasemusic.sh scripts/prepare-luci-app-pon-status.sh
python3 - <<'PY'
from pathlib import Path
for path in ("scripts/patch-airoha-npu-dashboard.py", "scripts/patch-hqos-package.py", "scripts/patch-pon-dts.py"):
    compile(Path(path).read_text(encoding="utf-8"), path, "exec")
PY
sh -n scripts/xg040md-runtime-check.sh scripts/xg040md-flash-info.sh
grep -Fq 'IMMORTALWRT_COMMIT' .github/workflows/build-ponwrt.yml
grep -Fq 'PON_DRIVERS_COMMIT' .github/workflows/build-ponwrt.yml
grep -Fq 'PON_USERSPACE_COMMIT' .github/workflows/build-ponwrt.yml
grep -Fq 'patch-pon-dts.py' diy-part1.sh
grep -Fq 'kmod-airoha-xpon' diy-part1.sh
grep -Fq 'airoha-pon-debug' diy-part1.sh
grep -Fq 'CONFIG_PACKAGE_kmod-airoha-xpon=y' configs/nokia_xg-040g-md-ubi.config
grep -Fq 'CONFIG_PACKAGE_airoha-pond=y' configs/nokia_xg-040g-md-ubi.config
grep -Fq 'CONFIG_PACKAGE_luci-app-pon=y' configs/nokia_xg-040g-md-ubi.config
grep -Fq 'CONFIG_PACKAGE_kmod-crypto-hw-eip93=y' configs/nokia_xg-040g-md-ubi.config
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch
grep -Fq 'dev_fill_forward_path' patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch
grep -Fq 'PSE_FC_TDMA_SHARE_DIS_MASK' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch
grep -Fq 'pon_calibration: calibration@2' scripts/patch-pon-dts.py
grep -Fq 'pon_serial: pon-serial@1a' scripts/patch-pon-dts.py
grep -Fq 'macaddr_factory_3e (1)' scripts/patch-pon-dts.py
! grep -Fq 'PONWRT_REPO=' upstream.lock
! grep -Fq 'PONWRT_COMMIT=' upstream.lock
grep -Fq 'SKYHIGH_PATCH_NAME' diy-part1.sh || { echo "::error::SkyHigh SPI-NAND workaround is not staged"; exit 1; }
grep -Fq 'spinand_read_page_wait' patches/xg-040g-md/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch || { echo "::error::SkyHigh read-wait helper missing"; exit 1; }
grep -Fq 'spinand->id.data[0] == 0x01' patches/xg-040g-md/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch || { echo "::error::SkyHigh manufacturer-ID guard missing"; exit 1; }
grep -Fq 'msecs_to_jiffies(400)' patches/xg-040g-md/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch || { echo "::error::SkyHigh bounded timeout missing"; exit 1; }
grep -Fq 'prepare-luci-app-pon-status.sh' diy-part1.sh || { echo "::error::diy-part1.sh must stage the ONU optics status package"; exit 1; }
grep -Fq 'luci-app-pon-status' diy-part1.sh || { echo "::error::ONU optics status package is not installed/indexed"; exit 1; }
sed -n '/^for p in /,/; do/p' diy-part1.sh | grep -Fq 'luci-app-pon-status' || { echo "::error::ONU optics package missing from tmp/.packageinfo validation list"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-app-pon-status=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::ONU optics status package is not selected"; exit 1; }
grep -Fq 'PON_STATUS_UI_COMMIT' upstream.lock || { echo "::error::ONU optics UI source pin missing"; exit 1; }
grep -Fq 'admin/status/overview' scripts/prepare-luci-app-pon-status.sh || { echo "::error::ONU optics ACL is not bound to the status overview route"; exit 1; }
grep -Fq 'STATUS_MENU' scripts/prepare-luci-app-pon-status.sh || { echo "::error::ONU optics status menu patch is missing"; exit 1; }
grep -Fq 'prepare-unblockneteasemusic.sh' diy-part1.sh || { echo "::error::diy-part1.sh must stage UnblockNeteaseMusic server and LuCI packages"; exit 1; }
grep -Fq 'UnblockNeteaseMusic luci-app-unblockneteasemusic' diy-part1.sh || { echo "::error::both UnblockNeteaseMusic packages must be indexed"; exit 1; }
grep -Fq 'luci-compat' scripts/prepare-unblockneteasemusic.sh || { echo "::error::Legacy Lua LuCI compatibility dependency handling is missing"; exit 1; }
grep -Fq 'SOURCE_COMMIT="14ce7c68f8576329f9fa41ea9288a0f03bfdbf45"' scripts/prepare-unblockneteasemusic.sh || { echo "::error::UnblockNeteaseMusic source commit pin changed"; exit 1; }

echo "[OK] ImmortalWrt base, PON feed pins, DTS overlay and EN7581 patch overlay checks passed."
