#!/usr/bin/env bash
set -Eeuo pipefail
# This branch is dedicated to the Nokia XG-040G-MD UBI profile.
# Fail fast if unrelated board configs are reintroduced.
config_entries=(configs/*)
if [[ "${#config_entries[@]}" -ne 1 || "${config_entries[0]}" != "configs/nokia_xg-040g-md-ubi.config" ]]; then
  echo "::error::configs/ must contain only configs/nokia_xg-040g-md-ubi.config"
  printf '  found: %s\\n' "${config_entries[@]}"
  exit 1
fi

required_files=(
  ".github/workflows/build-ponwrt.yml" ".github/workflows/verify-xg040md.yml"
  "configs/nokia_xg-040g-md-ubi.config" "diy-part1.sh" "diy-part2.sh" "upstream.lock"
  "scripts/check-xg040md-config.sh" "scripts/check-xg040md-repo.sh" "scripts/check-applied-airoha-patches.sh" "scripts/patch-pon-dts.py"
  "scripts/patch-airoha-npu-dashboard.py" "scripts/patch-hqos-package.py" "scripts/hqos-airoha-tc.lua"
  "scripts/prepare-zerotier.sh" "scripts/fix-kconfig-recursive-deps.py" "scripts/prepare-rtp2httpd.sh" "scripts/prepare-luci-app-pon-status.sh"
  "scripts/prepare-odhcpd-dynamic-pd-pool.sh" "scripts/check-odhcpd-pd-patch.py"
  "package/local/luci-app-pppoe-relay/Makefile"
  "package/local/luci-app-pppoe-relay/po/zh_Hans/pppoe-relay.po"
  "patches/odhcpd/README.md" "patches/odhcpd/100-dhcpv6-use-netifd-delegated-prefix-pool.patch"
  "patches/xg-040g-md/README.md"
  "patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch"
  "patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch"
  "patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch"
  "patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch"
  "patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch"
  "patches/xg-040g-md/947-net-airoha-initialize-lan-sram-congestion.patch"
  "patches/xg-040g-md/947-net-airoha-initialize-wan-sram-congestion.patch"
  "patches/xg-040g-md/951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch"
  "patches/xg-040g-md/951-02-net-airoha-preserve-bridge-ttl.patch"
  "patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch"
  "patches/xg-040g-md/996-net-airoha-export-dual-qdma-runtime-telemetry.patch"
  "patches/xg-040g-md/997-netfilter-carry-skb-priority-through-flowtable.patch"
  "patches/xg-040g-md/998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch"
  "patches/xg-040g-md/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch"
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
  "941-01-net-airoha-npu-expose-cached-firmware-info.patch"
  "941-02-net-airoha-decode-ipv6-smac-metadata.patch"
  "947-net-airoha-initialize-lan-sram-congestion.patch"
  "947-net-airoha-initialize-wan-sram-congestion.patch"
  "951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch"
  "951-02-net-airoha-preserve-bridge-ttl.patch"
  "995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch"
  "996-net-airoha-export-dual-qdma-runtime-telemetry.patch"
  "997-netfilter-carry-skb-priority-through-flowtable.patch"
  "998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch"
)
for f in "${required_files[@]}"; do
  [ -f "$f" ] || { echo "::error::Missing $f"; exit 1; }
done
for f in "${pon_patches[@]}"; do
  [ -s "patches/xg-040g-md/$f" ] || { echo "::error::Missing PON/EN7581 patch $f"; exit 1; }
done
# The pinned 310-10 official patch already implements both changes.
for obsolete in \
  "patches/xg-040g-md/310-11-net-airoha-disconnect-PHY-after-QDMA-teardown.patch" \
  "patches/xg-040g-md/310-12-net-airoha-use-port-lock-for-MIB-stats.patch"; do
  [ ! -e "$obsolete" ] || { echo "::error::Obsolete duplicate patch must not be shipped: $obsolete"; exit 1; }
done
! grep -Eq '^[[:space:]]+"310-(11|12)-' diy-part1.sh || { echo "::error::Obsolete 310-11/310-12 patches must not be staged"; exit 1; }
grep -Fq 'phylink_disconnect_phy(dev->phylink);' diy-part1.sh || { echo "::error::Official 310-10 phylink teardown is not verified"; exit 1; }

[ ! -e "files/usr/sbin/xg040md-ppe-diagnostics.sh" ] || { echo "::error::Temporary PPE diagnostic snapshot utility must not ship in firmware"; exit 1; }
! grep -Fq 'airoha_ppe_debugfs_config_show' "patches/xg-040g-md/925-net-airoha-add-PON-PPE-offload-metadata.patch" || { echo "::error::Temporary PPE register-dump debugfs node must not remain"; exit 1; }

source upstream.lock
grep -Fxq 'HQOS_REPO=https://github.com/coolsnowwolf/luci' upstream.lock || { echo "::error::HQoS repository pin is missing"; exit 1; }
grep -Fxq 'HQOS_COMMIT=aa40a0548aa587a67f3750e729bfaad47c158bdd' upstream.lock || { echo "::error::HQoS source commit pin is missing"; exit 1; }
grep -Fq 'strip_private_bsp_guard' scripts/patch-hqos-package.py || { echo "::error::HQoS must strip the closed-source PPE dependency"; exit 1; }
grep -Fq 'require("kmod-airoha-an7581-ppe" not in makefile' scripts/patch-hqos-package.py || { echo "::error::HQoS patcher must reject the private PPE package dependency"; exit 1; }
grep -Fq 'airoha_tc.lua' scripts/patch-hqos-package.py || { echo "::error::HQoS patcher must stage the open-source Airoha TC backend"; exit 1; }
grep -Fq 'htb default 1 offload' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha TC backend must request HTB hardware offload"; exit 1; }
grep -Fq 'ets bands 8 strict 4' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha TC backend must use eight ETS bands with four strict bands"; exit 1; }
grep -Fq 'quanta 1514 1514 1514 1514' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha ETS must configure exactly four WRR quanta"; exit 1; }
grep -Fq 'priomap 4 5 6 7 3 2 1 0 4 5 6 7 3 2 1 0' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha ETS priority map does not match the eight-band hardware layout"; exit 1; }
grep -Fq 'local ets_handle = 20 + minor' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha ETS qdisc handle must be a unique child-qdisc identifier"; exit 1; }
grep -Fq 'local channel = minor % 4' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha QDMA channel must derive from the HTB class minor"; exit 1; }
grep -Fq 'TC_H_MIN(opt->parent) % channels' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha ETS parent-class channel contract is missing"; exit 1; }
! grep -Fq 'ets_handle % 4 == channel' scripts/hqos-airoha-tc.lua || { echo "::error::obsolete ETS qdisc-handle channel assertion remains"; exit 1; }
grep -Fq 'qdma_default_channel_reserved = true' scripts/hqos-airoha-tc.lua || { echo "::error::default QDMA channel reservation is not exposed"; exit 1; }
grep -Fq 'qdma_engines = 2' scripts/hqos-airoha-tc.lua || { echo "::error::AN7581 must expose two QDMA engines"; exit 1; }
grep -Fq 'qdma_channels_per_engine = 4' scripts/hqos-airoha-tc.lua || { echo "::error::channel count must be per engine"; exit 1; }
grep -Fq 'qdma_queues_per_channel = 8' scripts/hqos-airoha-tc.lua || { echo "::error::queue count must be per channel"; exit 1; }
grep -Fq "runtime_initialization = 'unknown'" scripts/hqos-airoha-tc.lua || { echo "::error::QDMA runtime state must remain unknown until exported"; exit 1; }
grep -Fq "per_ring_counters = 'unavailable'" scripts/hqos-airoha-tc.lua || { echo "::error::per-ring counter support must not be overstated"; exit 1; }
grep -Fq "ppe_foe_path = 'not-implemented'" scripts/hqos-airoha-tc.lua || { echo "::error::PPE MAC classification must remain fail-closed"; exit 1; }
grep -Fq 'QDMA engines' scripts/patch-airoha-npu-dashboard.py || { echo "::error::dashboard must show both QDMA engines"; exit 1; }
grep -Fq 'Per-ring drop counters' scripts/patch-airoha-npu-dashboard.py || { echo "::error::dashboard must show per-ring telemetry state"; exit 1; }
grep -Fq 'skip_sw' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha MAC classifier must be hardware-only"; exit 1; }
grep -Fq 'Airoha TC upload MAC offload is not verified' scripts/hqos-airoha-tc.lua || { echo "::error::Unsupported upload MAC direction must fail closed"; exit 1; }
grep -Fq 'hardware_flowtable_offload() ~= false' scripts/patch-hqos-package.py || { echo "::error::CPU/IFB status must detect re-enabled hardware flow offload"; exit 1; }
grep -Fq "s.airoha_tc=backends['airoha-tc'].status()" scripts/patch-hqos-package.py || { echo "::error::HQoS manager must expose live read-only Airoha TC status"; exit 1; }
grep -Fq 'ubus call hqos status' scripts/patch-airoha-npu-dashboard.py || { echo "::error::SoC status page must consume the HQoS runtime status"; exit 1; }
grep -Fq '"hqos_status":%s' scripts/patch-airoha-npu-dashboard.py || { echo "::error::SoC status RPC JSON lacks the HQoS status object"; exit 1; }
grep -Fq 'function renderQdmaStatus(status)' scripts/patch-airoha-npu-dashboard.py || { echo "::error::SoC status page QDMA renderer is missing"; exit 1; }
grep -Fq 'QDMA Hardware QoS' scripts/patch-airoha-npu-dashboard.py || { echo "::error::SoC status page QDMA panel heading is missing"; exit 1; }
[ "$IMMORTALWRT_REPO" = "https://github.com/immortalwrt/immortalwrt" ]
[ "$IMMORTALWRT_BRANCH" = "master" ]
[ "$IMMORTALWRT_COMMIT" = "73bc086a62f951d96e5d7404f04c4d73e141cad2" ]
[ "$PON_DRIVERS_COMMIT" = "47ad31349807099cf84c8ca9fb1a3f10120ef9ee" ]
[ "$PON_USERSPACE_COMMIT" = "a903fcc80f4b89f9b9e59a02d3ba1fc5550819a5" ]
[ "$PON_STATUS_UI_REPO" = "https://github.com/naoki66/OpenWrt_ONU_CONFIG" ]
[ "$PON_STATUS_UI_BRANCH" = "main" ]
[ "$PON_STATUS_UI_COMMIT" = "3cb13560459f1d51136dac662baa1f399028b2b4" ]
[ "$PONWRT_REFERENCE_COMMIT" = "f6977f2947eb355b106470354feae3d14868fbdd" ]
[ "$AIROHA_NPU_UI_COMMIT" = "a4a1f20a01718f9cda99ffbba0095866ff2c7772" ]
[ "$AIROHA_AN7581_REFERENCE_COMMIT" = "f3c09fa03243b697a74cc2e2acf0b4dbd53ece65" ]
grep -Fq '934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch' diy-part1.sh
grep -Fq '935-net-airoha-reset-cached-state-before-rebinding-flow.patch' diy-part1.sh
grep -Fq '999-mt7530-trap-frames-to-conduit.patch' diy-part1.sh
grep -Fq 'CONFIG_PACKAGE_luci-app-ramfree=y' configs/nokia_xg-040g-md-ubi.config
grep -Fq 'CONFIG_PACKAGE_luci-i18n-ramfree-zh-cn=y' configs/nokia_xg-040g-md-ubi.config
! grep -Eq '^CONFIG_PACKAGE_MAC80211_(DEBUGFS|MESH)=(y|m)[ "$AIROHA_PSE_TDMA_SHARED_BUFFER_FIX_COMMIT" = "a3eb91fc593a50ea5b65c11213079618add7667e" ]
[ "$AIROHA_REFERENCE_KERNEL_FIXES_COMMIT" = "06d1a07eb36fcb9e733b07c617cf718fe0fb1237" ]
[ "$AIROHA_NPU_MAILBOX_ORDERING_FIX_COMMIT" = "ca676912a9fc9cd012e5ba3e15406736505263c2" ]

bash -n diy-part1.sh diy-part2.sh scripts/check-xg040md-config.sh scripts/check-xg040md-repo.sh scripts/check-applied-airoha-patches.sh
bash -n scripts/prepare-zerotier.sh scripts/prepare-rtp2httpd.sh scripts/prepare-luci-app-pon-status.sh scripts/prepare-odhcpd-dynamic-pd-pool.sh
python3 -m py_compile scripts/check-odhcpd-pd-patch.py
python3 - <<'PY'
from pathlib import Path
for path in ("scripts/patch-airoha-npu-dashboard.py", "scripts/patch-hqos-package.py", "scripts/fix-kconfig-recursive-deps.py", "scripts/patch-pon-dts.py"):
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
! grep -Eq '^CONFIG_PACKAGE_(kmod-crypto-hw-eip93|kmod-cryptodev|libopenssl-devcrypto)=(y|m)grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch
grep -Fq 'dev_fill_forward_path' patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch
grep -Fq 'patch-airoha-npu-dashboard.py" --mode stable' diy-part1.sh || { echo "::error::The MD branch must keep the stable 500-1400 MHz PLL policy"; exit 1; }
grep -Fq 'npu_hw_cores' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read the driver-reported core count"; exit 1; }
grep -Fq 'fw_version' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read cached driver firmware identity"; exit 1; }
grep -Fq 'PSE_FC_TDMA_SHARE_DIS_MASK' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch
grep -Fq 'fw_version' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'num_cores' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'AIROHA_FOE_MAC_SMAC_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'airoha_qdma_init_lan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-lan-sram-congestion.patch
grep -Fq 'airoha_qdma_init_wan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-wan-sram-congestion.patch
grep -Fq 'NFPROTO_BRIDGE' patches/xg-040g-md/951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch
grep -Fq 'AIROHA_FOE_IB1_BIND_TTL' patches/xg-040g-md/951-02-net-airoha-preserve-bridge-ttl.patch
grep -Fq 'dma_wmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
grep -Fq 'dma_rmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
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
! grep -Eq 'prepare-nft-qos|nft-qos|luci-app-nft-qos' diy-part1.sh || { echo "::error::Disabled nft-qos must not be staged, installed or indexed"; exit 1; }
! grep -Eqi 'prepare-unblockneteasemusic|UnblockNeteaseMusic|luci-app-unblockneteasemusic' diy-part1.sh || { echo "::error::UBNM must remain excluded from the default firmware"; exit 1; }
! grep -Fq 'NFT_QOS_' upstream.lock || { echo "::error::Retired nft-qos source pins must be removed"; exit 1; }

PPP_RELAY_MAKEFILE="package/local/luci-app-pppoe-relay/Makefile"
grep -Fxq 'LUCI_DEPENDS:=+luci-compat +rp-pppoe-common +rp-pppoe-relay' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay LuCI dependency declaration changed or is incomplete"
  exit 1
}
grep -Fq 'include $(TOPDIR)/feeds/luci/luci.mk' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay package must use the active LuCI build infrastructure"
  exit 1
}
[ ! -e package/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay ] || {
  echo "::error::Local PPPoE Relay UI must not ship a duplicate init script"
  exit 1
}

echo "[OK] ImmortalWrt base, PON feed pins, DTS overlay and EN7581 patch overlay checks passed."
 configs/nokia_xg-040g-md-ubi.config
grep -Fq '# CONFIG_PACKAGE_kmod-crypto-hw-eip93 is not set' configs/nokia_xg-040g-md-ubi.config
grep -Fq '# CONFIG_PACKAGE_kmod-cryptodev is not set' configs/nokia_xg-040g-md-ubi.config
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch
grep -Fq 'dev_fill_forward_path' patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch
grep -Fq 'patch-airoha-npu-dashboard.py" --mode stable' diy-part1.sh || { echo "::error::The MD branch must keep the stable 500-1400 MHz PLL policy"; exit 1; }
grep -Fq 'npu_hw_cores' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read the driver-reported core count"; exit 1; }
grep -Fq 'fw_version' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read cached driver firmware identity"; exit 1; }
grep -Fq 'PSE_FC_TDMA_SHARE_DIS_MASK' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch
grep -Fq 'fw_version' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'num_cores' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'AIROHA_FOE_MAC_SMAC_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'airoha_qdma_init_lan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-lan-sram-congestion.patch
grep -Fq 'airoha_qdma_init_wan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-wan-sram-congestion.patch
grep -Fq 'NFPROTO_BRIDGE' patches/xg-040g-md/951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch
grep -Fq 'AIROHA_FOE_IB1_BIND_TTL' patches/xg-040g-md/951-02-net-airoha-preserve-bridge-ttl.patch
grep -Fq 'dma_wmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
grep -Fq 'dma_rmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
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
! grep -Eq 'prepare-nft-qos|nft-qos|luci-app-nft-qos' diy-part1.sh || { echo "::error::Disabled nft-qos must not be staged, installed or indexed"; exit 1; }
! grep -Eqi 'prepare-unblockneteasemusic|UnblockNeteaseMusic|luci-app-unblockneteasemusic' diy-part1.sh || { echo "::error::UBNM must remain excluded from the default firmware"; exit 1; }
! grep -Fq 'NFT_QOS_' upstream.lock || { echo "::error::Retired nft-qos source pins must be removed"; exit 1; }

PPP_RELAY_MAKEFILE="package/local/luci-app-pppoe-relay/Makefile"
grep -Fxq 'LUCI_DEPENDS:=+luci-compat +rp-pppoe-common +rp-pppoe-relay' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay LuCI dependency declaration changed or is incomplete"
  exit 1
}
grep -Fq 'include $(TOPDIR)/feeds/luci/luci.mk' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay package must use the active LuCI build infrastructure"
  exit 1
}
[ ! -e package/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay ] || {
  echo "::error::Local PPPoE Relay UI must not ship a duplicate init script"
  exit 1
}

echo "[OK] ImmortalWrt base, PON feed pins, DTS overlay and EN7581 patch overlay checks passed."
 configs/nokia_xg-040g-md-ubi.config
! grep -Eq 'WIFI_5G_(COUNTRY|CHANNEL|HTMODE|FALLBACK)' .github/workflows/build-ponwrt.yml
! grep -Eq '^CONFIG_PACKAGE_(kmod-(mac80211|cfg80211|mt76[^=]*)|wpad[^=]*|hostapd[^=]*|wireless-regdb|iw|iwinfo|znxt-zn515-mt7916-eeprom)=(y|m)[ "$AIROHA_PSE_TDMA_SHARED_BUFFER_FIX_COMMIT" = "a3eb91fc593a50ea5b65c11213079618add7667e" ]
[ "$AIROHA_REFERENCE_KERNEL_FIXES_COMMIT" = "06d1a07eb36fcb9e733b07c617cf718fe0fb1237" ]
[ "$AIROHA_NPU_MAILBOX_ORDERING_FIX_COMMIT" = "ca676912a9fc9cd012e5ba3e15406736505263c2" ]

bash -n diy-part1.sh diy-part2.sh scripts/check-xg040md-config.sh scripts/check-xg040md-repo.sh scripts/check-applied-airoha-patches.sh
bash -n scripts/prepare-zerotier.sh scripts/prepare-rtp2httpd.sh scripts/prepare-luci-app-pon-status.sh scripts/prepare-odhcpd-dynamic-pd-pool.sh
python3 -m py_compile scripts/check-odhcpd-pd-patch.py
python3 - <<'PY'
from pathlib import Path
for path in ("scripts/patch-airoha-npu-dashboard.py", "scripts/patch-hqos-package.py", "scripts/fix-kconfig-recursive-deps.py", "scripts/patch-pon-dts.py"):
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
! grep -Eq '^CONFIG_PACKAGE_(kmod-crypto-hw-eip93|kmod-cryptodev|libopenssl-devcrypto)=(y|m)grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch
grep -Fq 'dev_fill_forward_path' patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch
grep -Fq 'patch-airoha-npu-dashboard.py" --mode stable' diy-part1.sh || { echo "::error::The MD branch must keep the stable 500-1400 MHz PLL policy"; exit 1; }
grep -Fq 'npu_hw_cores' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read the driver-reported core count"; exit 1; }
grep -Fq 'fw_version' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read cached driver firmware identity"; exit 1; }
grep -Fq 'PSE_FC_TDMA_SHARE_DIS_MASK' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch
grep -Fq 'fw_version' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'num_cores' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'AIROHA_FOE_MAC_SMAC_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'airoha_qdma_init_lan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-lan-sram-congestion.patch
grep -Fq 'airoha_qdma_init_wan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-wan-sram-congestion.patch
grep -Fq 'NFPROTO_BRIDGE' patches/xg-040g-md/951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch
grep -Fq 'AIROHA_FOE_IB1_BIND_TTL' patches/xg-040g-md/951-02-net-airoha-preserve-bridge-ttl.patch
grep -Fq 'dma_wmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
grep -Fq 'dma_rmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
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
! grep -Eq 'prepare-nft-qos|nft-qos|luci-app-nft-qos' diy-part1.sh || { echo "::error::Disabled nft-qos must not be staged, installed or indexed"; exit 1; }
! grep -Eqi 'prepare-unblockneteasemusic|UnblockNeteaseMusic|luci-app-unblockneteasemusic' diy-part1.sh || { echo "::error::UBNM must remain excluded from the default firmware"; exit 1; }
! grep -Fq 'NFT_QOS_' upstream.lock || { echo "::error::Retired nft-qos source pins must be removed"; exit 1; }

PPP_RELAY_MAKEFILE="package/local/luci-app-pppoe-relay/Makefile"
grep -Fxq 'LUCI_DEPENDS:=+luci-compat +rp-pppoe-common +rp-pppoe-relay' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay LuCI dependency declaration changed or is incomplete"
  exit 1
}
grep -Fq 'include $(TOPDIR)/feeds/luci/luci.mk' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay package must use the active LuCI build infrastructure"
  exit 1
}
[ ! -e package/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay ] || {
  echo "::error::Local PPPoE Relay UI must not ship a duplicate init script"
  exit 1
}

echo "[OK] ImmortalWrt base, PON feed pins, DTS overlay and EN7581 patch overlay checks passed."
 configs/nokia_xg-040g-md-ubi.config
grep -Fq '# CONFIG_PACKAGE_kmod-crypto-hw-eip93 is not set' configs/nokia_xg-040g-md-ubi.config
grep -Fq '# CONFIG_PACKAGE_kmod-cryptodev is not set' configs/nokia_xg-040g-md-ubi.config
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch
grep -Fq 'dev_fill_forward_path' patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch
grep -Fq 'patch-airoha-npu-dashboard.py" --mode stable' diy-part1.sh || { echo "::error::The MD branch must keep the stable 500-1400 MHz PLL policy"; exit 1; }
grep -Fq 'npu_hw_cores' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read the driver-reported core count"; exit 1; }
grep -Fq 'fw_version' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read cached driver firmware identity"; exit 1; }
grep -Fq 'PSE_FC_TDMA_SHARE_DIS_MASK' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch
grep -Fq 'fw_version' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'num_cores' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'AIROHA_FOE_MAC_SMAC_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'airoha_qdma_init_lan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-lan-sram-congestion.patch
grep -Fq 'airoha_qdma_init_wan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-wan-sram-congestion.patch
grep -Fq 'NFPROTO_BRIDGE' patches/xg-040g-md/951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch
grep -Fq 'AIROHA_FOE_IB1_BIND_TTL' patches/xg-040g-md/951-02-net-airoha-preserve-bridge-ttl.patch
grep -Fq 'dma_wmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
grep -Fq 'dma_rmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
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
! grep -Eq 'prepare-nft-qos|nft-qos|luci-app-nft-qos' diy-part1.sh || { echo "::error::Disabled nft-qos must not be staged, installed or indexed"; exit 1; }
! grep -Eqi 'prepare-unblockneteasemusic|UnblockNeteaseMusic|luci-app-unblockneteasemusic' diy-part1.sh || { echo "::error::UBNM must remain excluded from the default firmware"; exit 1; }
! grep -Fq 'NFT_QOS_' upstream.lock || { echo "::error::Retired nft-qos source pins must be removed"; exit 1; }

PPP_RELAY_MAKEFILE="package/local/luci-app-pppoe-relay/Makefile"
grep -Fxq 'LUCI_DEPENDS:=+luci-compat +rp-pppoe-common +rp-pppoe-relay' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay LuCI dependency declaration changed or is incomplete"
  exit 1
}
grep -Fq 'include $(TOPDIR)/feeds/luci/luci.mk' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay package must use the active LuCI build infrastructure"
  exit 1
}
[ ! -e package/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay ] || {
  echo "::error::Local PPPoE Relay UI must not ship a duplicate init script"
  exit 1
}

echo "[OK] ImmortalWrt base, PON feed pins, DTS overlay and EN7581 patch overlay checks passed."
 configs/nokia_xg-040g-md-ubi.config
[ "$AIROHA_PSE_TDMA_SHARED_BUFFER_FIX_COMMIT" = "a3eb91fc593a50ea5b65c11213079618add7667e" ]
[ "$AIROHA_REFERENCE_KERNEL_FIXES_COMMIT" = "06d1a07eb36fcb9e733b07c617cf718fe0fb1237" ]
[ "$AIROHA_NPU_MAILBOX_ORDERING_FIX_COMMIT" = "ca676912a9fc9cd012e5ba3e15406736505263c2" ]

bash -n diy-part1.sh diy-part2.sh scripts/check-xg040md-config.sh scripts/check-xg040md-repo.sh scripts/check-applied-airoha-patches.sh
bash -n scripts/prepare-zerotier.sh scripts/prepare-rtp2httpd.sh scripts/prepare-luci-app-pon-status.sh scripts/prepare-odhcpd-dynamic-pd-pool.sh
python3 -m py_compile scripts/check-odhcpd-pd-patch.py
python3 - <<'PY'
from pathlib import Path
for path in ("scripts/patch-airoha-npu-dashboard.py", "scripts/patch-hqos-package.py", "scripts/fix-kconfig-recursive-deps.py", "scripts/patch-pon-dts.py"):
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
! grep -Eq '^CONFIG_PACKAGE_(kmod-crypto-hw-eip93|kmod-cryptodev|libopenssl-devcrypto)=(y|m)grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch
grep -Fq 'dev_fill_forward_path' patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch
grep -Fq 'patch-airoha-npu-dashboard.py" --mode stable' diy-part1.sh || { echo "::error::The MD branch must keep the stable 500-1400 MHz PLL policy"; exit 1; }
grep -Fq 'npu_hw_cores' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read the driver-reported core count"; exit 1; }
grep -Fq 'fw_version' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read cached driver firmware identity"; exit 1; }
grep -Fq 'PSE_FC_TDMA_SHARE_DIS_MASK' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch
grep -Fq 'fw_version' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'num_cores' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'AIROHA_FOE_MAC_SMAC_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'airoha_qdma_init_lan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-lan-sram-congestion.patch
grep -Fq 'airoha_qdma_init_wan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-wan-sram-congestion.patch
grep -Fq 'NFPROTO_BRIDGE' patches/xg-040g-md/951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch
grep -Fq 'AIROHA_FOE_IB1_BIND_TTL' patches/xg-040g-md/951-02-net-airoha-preserve-bridge-ttl.patch
grep -Fq 'dma_wmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
grep -Fq 'dma_rmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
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
! grep -Eq 'prepare-nft-qos|nft-qos|luci-app-nft-qos' diy-part1.sh || { echo "::error::Disabled nft-qos must not be staged, installed or indexed"; exit 1; }
! grep -Eqi 'prepare-unblockneteasemusic|UnblockNeteaseMusic|luci-app-unblockneteasemusic' diy-part1.sh || { echo "::error::UBNM must remain excluded from the default firmware"; exit 1; }
! grep -Fq 'NFT_QOS_' upstream.lock || { echo "::error::Retired nft-qos source pins must be removed"; exit 1; }

PPP_RELAY_MAKEFILE="package/local/luci-app-pppoe-relay/Makefile"
grep -Fxq 'LUCI_DEPENDS:=+luci-compat +rp-pppoe-common +rp-pppoe-relay' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay LuCI dependency declaration changed or is incomplete"
  exit 1
}
grep -Fq 'include $(TOPDIR)/feeds/luci/luci.mk' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay package must use the active LuCI build infrastructure"
  exit 1
}
[ ! -e package/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay ] || {
  echo "::error::Local PPPoE Relay UI must not ship a duplicate init script"
  exit 1
}

echo "[OK] ImmortalWrt base, PON feed pins, DTS overlay and EN7581 patch overlay checks passed."
 configs/nokia_xg-040g-md-ubi.config
grep -Fq '# CONFIG_PACKAGE_kmod-crypto-hw-eip93 is not set' configs/nokia_xg-040g-md-ubi.config
grep -Fq '# CONFIG_PACKAGE_kmod-cryptodev is not set' configs/nokia_xg-040g-md-ubi.config
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch
grep -Fq 'dev_fill_forward_path' patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch
grep -Fq 'patch-airoha-npu-dashboard.py" --mode stable' diy-part1.sh || { echo "::error::The MD branch must keep the stable 500-1400 MHz PLL policy"; exit 1; }
grep -Fq 'npu_hw_cores' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read the driver-reported core count"; exit 1; }
grep -Fq 'fw_version' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU dashboard must read cached driver firmware identity"; exit 1; }
grep -Fq 'PSE_FC_TDMA_SHARE_DIS_MASK' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch
grep -Fq 'fw_version' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'num_cores' patches/xg-040g-md/941-01-net-airoha-npu-expose-cached-firmware-info.patch
grep -Fq 'AIROHA_FOE_MAC_SMAC_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/941-02-net-airoha-decode-ipv6-smac-metadata.patch
grep -Fq 'airoha_qdma_init_lan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-lan-sram-congestion.patch
grep -Fq 'airoha_qdma_init_wan_sram_congestion' patches/xg-040g-md/947-net-airoha-initialize-wan-sram-congestion.patch
grep -Fq 'NFPROTO_BRIDGE' patches/xg-040g-md/951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch
grep -Fq 'AIROHA_FOE_IB1_BIND_TTL' patches/xg-040g-md/951-02-net-airoha-preserve-bridge-ttl.patch
grep -Fq 'dma_wmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
grep -Fq 'dma_rmb();' patches/xg-040g-md/995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch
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
! grep -Eq 'prepare-nft-qos|nft-qos|luci-app-nft-qos' diy-part1.sh || { echo "::error::Disabled nft-qos must not be staged, installed or indexed"; exit 1; }
! grep -Eqi 'prepare-unblockneteasemusic|UnblockNeteaseMusic|luci-app-unblockneteasemusic' diy-part1.sh || { echo "::error::UBNM must remain excluded from the default firmware"; exit 1; }
! grep -Fq 'NFT_QOS_' upstream.lock || { echo "::error::Retired nft-qos source pins must be removed"; exit 1; }

PPP_RELAY_MAKEFILE="package/local/luci-app-pppoe-relay/Makefile"
grep -Fxq 'LUCI_DEPENDS:=+luci-compat +rp-pppoe-common +rp-pppoe-relay' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay LuCI dependency declaration changed or is incomplete"
  exit 1
}
grep -Fq 'include $(TOPDIR)/feeds/luci/luci.mk' "$PPP_RELAY_MAKEFILE" || {
  echo "::error::Local PPPoE Relay package must use the active LuCI build infrastructure"
  exit 1
}
[ ! -e package/local/luci-app-pppoe-relay/root/etc/init.d/pppoe-relay ] || {
  echo "::error::Local PPPoE Relay UI must not ship a duplicate init script"
  exit 1
}

echo "[OK] ImmortalWrt base, PON feed pins, DTS overlay and EN7581 patch overlay checks passed."
