#!/usr/bin/env bash
set -Eeuo pipefail
required_files=(
".github/workflows/build-ponwrt.yml"
".github/workflows/verify-xg040md.yml"
"configs/nokia_xg-040g-md-ubi.config"
"diy-part1.sh" "diy-part2.sh"
"scripts/check-xg040md-config.sh" "scripts/check-xg040md-repo.sh" "scripts/patch-airoha-npu-dashboard.py" "scripts/patch-hqos-package.py" "scripts/prepare-zerotier.sh"
"scripts/xg040md-runtime-check.sh" "scripts/xg040md-flash-info.sh" "scripts/prepare-nft-qos.sh" "scripts/prepare-rtp2httpd.sh" "scripts/prepare-unblockneteasemusic.sh" "scripts/prepare-luci-app-pon-status.sh"
"files/etc/uci-defaults/99-xg040md-network-policy" "files/etc/hotplug.d/net/98-xg040md-lldp" "files/etc/sysctl.d/99-xg040md-network.conf" "files/etc/nftables.d/30-xg040md-discovery-notrack.nft"
"files/etc/init.d/xg040md-cpufreq" "files/usr/sbin/xg040md-ppe-bind-rate.sh" "files/usr/sbin/xg040md-ppe-diagnostics.sh"
"upstream.lock" "docs/XG-040G-MD.md" "docs/AN7581-PPE-FLOW-OFFLOAD-REFERENCE.md" "patches/xg-040g-md/README.md" "patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch" "patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch" "patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch" "patches/xg-040g-md/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch" "patches/zerotier/0006-add-support-for-miniupnpc-2.2.8.patch"
)
for f in "${required_files[@]}"; do [ -f "$f" ] || { echo "::error::Missing $f"; exit 1; }; done
[ ! -e diy-part3.sh ] || { echo "::error::diy-part3.sh should be removed"; exit 1; }
bash -n diy-part1.sh diy-part2.sh scripts/check-xg040md-config.sh scripts/check-xg040md-repo.sh scripts/prepare-zerotier.sh scripts/prepare-nft-qos.sh scripts/prepare-rtp2httpd.sh scripts/prepare-unblockneteasemusic.sh scripts/prepare-luci-app-pon-status.sh
python3 -c 'compile(open("scripts/patch-airoha-npu-dashboard.py", encoding="utf-8").read(), "scripts/patch-airoha-npu-dashboard.py", "exec"); compile(open("scripts/patch-hqos-package.py", encoding="utf-8").read(), "scripts/patch-hqos-package.py", "exec")'
sh -n scripts/xg040md-runtime-check.sh scripts/xg040md-flash-info.sh files/usr/sbin/xg040md-ppe-diagnostics.sh files/etc/uci-defaults/99-xg040md-network-policy files/etc/hotplug.d/net/98-xg040md-lldp files/etc/init.d/xg040md-cpufreq files/usr/sbin/xg040md-ppe-bind-rate.sh
grep -q "nokia_xg-040g-md-ubi" .github/workflows/build-ponwrt.yml
grep -q "PONWRT_COMMIT" .github/workflows/build-ponwrt.yml
grep -Fq 'patch-airoha-npu-dashboard.py" --mode experimental' diy-part1.sh || { echo "::error::diy-part1.sh must apply the experimental NPU dashboard patch on the combined branch"; exit 1; }
grep -Fxq 'HQOS_REPO=https://github.com/coolsnowwolf/luci' upstream.lock || { echo "::error::HQoS repository pin is missing"; exit 1; }
grep -Fxq 'HQOS_COMMIT=0ad50b4efbd663fbba676971b7e67b6949209ed5' upstream.lock || { echo "::error::HQoS source commit pin is missing"; exit 1; }
grep -Fq 'kmod-airoha-an7581-ppe' scripts/patch-hqos-package.py || { echo "::error::HQoS patcher must remove the unavailable BSP PPE module dependency"; exit 1; }
grep -Fxq 'AIROHA_NPU_UI_COMMIT=56febd36be0789b8f2f1fcb46041a3e82cd88ec3' upstream.lock || { echo "::error::luci-app-airoha-npu must be pinned to reviewed v1.3.1 source"; exit 1; }
grep -Fxq 'LUCI_ZEROTIER_REPO=https://github.com/Ser9ei/luci-app-zerotier' upstream.lock || { echo "::error::Unexpected ZeroTier LuCI repository"; exit 1; }
grep -Fxq 'LUCI_ZEROTIER_TAG=v1.2.4' upstream.lock || { echo "::error::luci-app-zerotier must be pinned to v1.2.4"; exit 1; }
grep -Fxq 'LUCI_ZEROTIER_COMMIT=aa4d96c319adb11ff24b06a6a3945fa979fd9faf' upstream.lock || { echo "::error::Unexpected ZeroTier LuCI commit"; exit 1; }
grep -Fxq 'ZEROTIER_VERSION=1.16.2' upstream.lock || { echo "::error::ZeroTier daemon must be pinned to 1.16.2"; exit 1; }
grep -Fxq 'ZEROTIER_COMMIT=fc5c3ec22090b5b2a0f274e863651fe9ca489bf4' upstream.lock || { echo "::error::Unexpected ZeroTier 1.16.2 source commit"; exit 1; }
grep -Fq 'refs/tags/$ZEROTIER_VERSION^{}' scripts/prepare-zerotier.sh || { echo "::error::ZeroTier annotated tag must resolve to the locked commit"; exit 1; }
grep -Fxq 'ZEROTIER_SHA256=2c607f573c6e38815433af289d364a689a203b18b51125f06c4472014d0657f0' upstream.lock || { echo "::error::Unexpected ZeroTier 1.16.2 source hash"; exit 1; }
grep -Fq 'ZT_NONFREE=0' scripts/prepare-zerotier.sh || { echo "::error::ZeroTier build must exclude non-free controller components"; exit 1; }
grep -Fq 'PKG_LICENSE "MPL-2.0"' scripts/prepare-zerotier.sh || { echo "::error::ZeroTier 1.16.2 MPL-2.0 license pin is missing"; exit 1; }
grep -Fq 'set_make_var PKG_RELEASE "1"' scripts/prepare-zerotier.sh || { echo "::error::ZeroTier PKG_RELEASE must match the active ImmortalWrt feed"; exit 1; }
grep -Fxq 'NFT_QOS_REPO=https://github.com/rosywrt/nft-qos' upstream.lock || { echo "::error::Unexpected nft-qos source repository"; exit 1; }
grep -Fxq 'NFT_QOS_COMMIT=2458d96e93964df4366cc01aa02a4b2296188eb6' upstream.lock || { echo "::error::Unexpected nft-qos source commit"; exit 1; }
grep -Fq 'prepare-nft-qos.sh' diy-part1.sh || { echo "::error::diy-part1.sh must prepare the pinned nft-qos packages"; exit 1; }
grep -Fq 'luci-app-nft-qos' diy-part1.sh || { echo "::error::luci-app-nft-qos must be installed from custom feed"; exit 1; }
grep -Fq "option limit_enable '0'" scripts/prepare-nft-qos.sh || { echo "::error::nft-qos must default to disabled rate limiting"; exit 1; }
grep -Fq 'prepare-zerotier.sh' diy-part1.sh || { echo "::error::diy-part1.sh must prepare the pinned ZeroTier packages"; exit 1; }
grep -Fq 'MINIUPNPC_API_VERSION < 18' patches/zerotier/0006-add-support-for-miniupnpc-2.2.8.patch || { echo "::error::ZeroTier miniupnpc 2.2.8 compatibility patch is missing"; exit 1; }
grep -Fq 'UPNP_GetValidIGD(devlist, &urls, &data, lanaddr, sizeof(lanaddr), NULL, 0)' patches/zerotier/0006-add-support-for-miniupnpc-2.2.8.patch || { echo "::error::miniupnpc 2.2.8 call signature missing"; exit 1; }
grep -Fq 'devmem_dec() {' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require the upstream Frame Engine safe-read fix"; exit 1; }
grep -Fq "tr -d" scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require JSON control-character escaping"; exit 1; }
grep -Fq 'a-zA-Z0-9' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require the expanded firmware-version parser"; exit 1; }
grep -Fq 'LUCI_NAME:=luci-app-airoha-npu' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require explicit feed package naming"; exit 1; }
grep -Fq '*cpu-die*|*cpu_die*' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require CPU-die temperature selection"; exit 1; }
grep -Fq '/lib/firmware/airoha/en7581_npu_rv32.bin' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require the driver firmware fallback"; exit 1; }
grep -Fq '("1500" if mode == "experimental" else "1400")' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must enforce 1400 MHz stable and 1500 MHz experimental PLL ceilings"; exit 1; }
grep -Fq 'CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y' diy-part1.sh || { echo "::error::conservative cpufreq default patch is missing"; exit 1; }
grep -Fq 'CONFIG_BUSYBOX_CONFIG_DEVMEM=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::BusyBox devmem is required for Frame Engine/PLL register access"; exit 1; }
grep -Fq 'CONFIG_NET_AIROHA_FLOW_STATS is not set' diy-part1.sh || { echo "::error::diy-part1.sh must keep optional AN7581 flow stats disabled for the first PPE offload experiment"; exit 1; }
! grep -Fq 'CONFIG_NET_AIROHA_FLOW_STATS=y' diy-part1.sh || { echo "::error::diy-part1.sh must not force-enable optional flow statistics"; exit 1; }
! grep -q '^CONFIG_KERNEL_NET_AIROHA_FLOW_STATS=' configs/nokia_xg-040g-md-ubi.config || { echo "::error::Do not use unsupported top-level CONFIG_KERNEL_NET_AIROHA_FLOW_STATS"; exit 1; }
! grep -q "DIY_P3_SH" .github/workflows/build-ponwrt.yml
! grep -q "QiuSimons/luci-app-dae" diy-part1.sh
! grep -q "QiuSimons/luci-app-honk" diy-part1.sh
! grep -q "vernesong/OpenClash" diy-part1.sh
! grep -q "CONFIG_CRYPTO_DEV_EIP93=m" .github/workflows/build-ponwrt.yml
[ ! -e patches/181-v7.4-net-airoha-handle-RX_NO_CPU_DSCP-interrupt.patch ] || { echo "::error::Do not carry the withdrawn RX_NO_CPU_DSCP interrupt patch"; exit 1; }
grep -Fq 'e84b89f17a12a7cfc526eb1c18ac02e8777e18c9' diy-part1.sh || { echo "::error::diy-part1.sh must pin the reviewed RX ring-size patch"; exit 1; }
! grep -q 'AIROHA_RX_PATCH' diy-part1.sh || { echo "::error::Do not inject the withdrawn RX_NO_CPU_DSCP interrupt patch"; exit 1; }
grep -Fq 'rm -f "$AIROHA_PATCH_DIR/181-v7.4-net-airoha-handle-RX_NO_CPU_DSCP-interrupt.patch"' diy-part1.sh || { echo "::error::diy-part1.sh must clean a stale withdrawn RX patch from reused build workdirs"; exit 1; }
grep -Fq 'Reset Drop Baseline' scripts/patch-airoha-npu-dashboard.py || { echo "::error::PSE drop baseline UI is missing"; exit 1; }
grep -Fq 'luci-app-hqos' diy-part1.sh || { echo "::error::HQoS package staging is missing"; exit 1; }
grep -Fq "printf '5 5\\n' > \"\$NODE\"" files/usr/sbin/xg040md-ppe-bind-rate.sh || { echo "::error::PPE recommended bind threshold must be 5 pps for L2B/L3"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-app-hqos=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::HQoS is not selected"; exit 1; }
grep -Fxq 'AIROHA_PPE_REFERENCE_REPO=https://github.com/wuziwei/ponwrt-ZN504-HG5585F' upstream.lock || { echo "::error::AN7581 PPE reference repository pin missing"; exit 1; }
grep -Fxq 'AIROHA_PPE_REFERENCE_COMMIT=943daccd07e31c73a31772f91bc10f7bd308076c' upstream.lock || { echo "::error::AN7581 PPE reference snapshot pin missing"; exit 1; }
grep -Fxq 'AIROHA_PSE_TDMA_SHARED_BUFFER_FIX_COMMIT=d3a1bdbe0df270a60698161c352eeca580ef472b' upstream.lock || { echo "::error::EN7581 TDMA PSE fix commit pin missing"; exit 1; }
grep -Fq 'AIROHA_TDMA_PSE_PATCH' diy-part1.sh || { echo "::error::diy-part1.sh must stage the EN7581 TDMA PSE shared-buffer fix"; exit 1; }
grep -Fq 'PSE_FC_TDMA_SHARE_DIS_MASK' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch || { echo "::error::EN7581 TDMA PSE shared-buffer disable bit patch missing"; exit 1; }
grep -Fq 'REG_FE_PSE_FC_CFG' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch || { echo "::error::PSE flow-control register patch missing"; exit 1; }
grep -Fq 'airoha_is_7581(eth)' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch || { echo "::error::PSE TDMA fix must be gated to EN7581"; exit 1; }
grep -Fq 'airoha_fe_clear(eth, REG_FE_PSE_FC_CFG' patches/xg-040g-md/933-net-airoha-enable-tdma-pse-shared-buffer.patch || { echo "::error::PSE TDMA shared-buffer clear operation missing"; exit 1; }

grep -Fq 'AIROHA_IPV6_PPPOE_PATCH' diy-part1.sh || { echo "::error::diy-part1.sh must stage the AN7581 IPv6 PPPoE PPE fix"; exit 1; }
grep -Fq 'AIROHA_BRIDGE_PORT_PATCH' diy-part1.sh || { echo "::error::diy-part1.sh must stage the bridge-slave PPE offload fix"; exit 1; }
grep -Fq 'AIROHA_FOE_MAC_PPPOE_ID' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch || { echo "::error::PPPoE session-ID preservation patch hunk missing"; exit 1; }
grep -Fq 'PPE_PKT_TYPE_IPV6_ROUTE_3T' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch || { echo "::error::IPv6 PPE stats safety hunk missing"; exit 1; }
grep -Fq 'VLAN_ETH_HLEN + 16' patches/xg-040g-md/931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch || { echo "::error::PPPoE/VLAN MTU headroom hunk missing"; exit 1; }
grep -Fq 'dev_fill_forward_path' patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch || { echo "::error::Lockless bridge slave resolution patch missing"; exit 1; }
! grep -Eq '^\+[[:space:]]*.*br_fdb_find_port' patches/xg-040g-md/932-net-airoha-ppe-support-bridge-fdb-port-offload.patch || { echo "::error::Do not use RTNL-dependent br_fdb_find_port in PPE flowtable worker"; exit 1; }
for key in flow_offloading flow_offloading_hw; do
  grep -Fq "set firewall.@defaults[0].${key}='1'" files/etc/uci-defaults/99-xg040md-network-policy || { echo "::error::experimental ${key} must default to enabled"; exit 1; }
  ! grep -Fq "set firewall.@defaults[0].${key}='0'" files/etc/uci-defaults/99-xg040md-network-policy || { echo "::error::experimental ${key} must not be forced off"; exit 1; }
done
grep -Fq "set network.globals.packet_steering='0'" files/etc/uci-defaults/99-xg040md-network-policy || { echo "::error::packet steering must default to disabled"; exit 1; }
grep -Fxq 'PON_STATUS_UI_REPO=https://github.com/naoki66/OpenWrt_ONU_CONFIG' upstream.lock || { echo "::error::ONU optics UI repository pin missing"; exit 1; }
grep -Fxq 'PON_STATUS_UI_COMMIT=3cb13560459f1d51136dac662baa1f399028b2b4' upstream.lock || { echo "::error::ONU optics UI source commit pin missing"; exit 1; }
grep -Fq 'prepare-luci-app-pon-status.sh' diy-part1.sh || { echo "::error::diy-part1.sh must stage the pinned ONU optics status application"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-app-pon-status=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::ONU optics status application is not selected"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-i18n-pon-zh-cn=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::PON Chinese translation is not selected"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-mod-dashboard=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::LuCI dashboard module is not selected"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_kmod-cryptodev=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::cryptodev userspace interface is not selected"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_libopenssl-devcrypto=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::OpenSSL devcrypto integration is not selected"; exit 1; }
grep -Fxq 'RTP2HTTPD_REPO=https://github.com/stackia/rtp2httpd' upstream.lock || { echo "::error::rtp2httpd repository pin missing"; exit 1; }
grep -Fxq 'RTP2HTTPD_VERSION=3.17.2' upstream.lock || { echo "::error::rtp2httpd version pin missing"; exit 1; }
grep -Fxq 'RTP2HTTPD_COMMIT=a54b5ebfbfd7155054900e4dd6e88387053d2160' upstream.lock || { echo "::error::rtp2httpd commit pin missing"; exit 1; }
grep -Fq 'prepare-rtp2httpd.sh' diy-part1.sh || { echo "::error::rtp2httpd package staging missing"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_rtp2httpd=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::rtp2httpd daemon is not selected"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-app-rtp2httpd=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::rtp2httpd LuCI app is not selected"; exit 1; }

grep -Fq 'CONFIG_PACKAGE_luci-i18n-rtp2httpd-zh-cn=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::rtp2httpd Chinese translation is not selected"; exit 1; }
grep -Fq '# CONFIG_PACKAGE_msd_lite is not set' configs/nokia_xg-040g-md-ubi.config || { echo "::error::msd_lite must remain disabled"; exit 1; }
grep -Fq 'net.core.rmem_max = 16777216' files/etc/sysctl.d/99-xg040md-network.conf || { echo "::error::16 MiB socket receive-buffer ceiling missing"; exit 1; }
grep -Fq 'net.core.wmem_max = 16777216' files/etc/sysctl.d/99-xg040md-network.conf || { echo "::error::16 MiB socket send-buffer ceiling missing"; exit 1; }
grep -Fq 'net.ipv4.tcp_rmem = 4096 87380 16777216' files/etc/sysctl.d/99-xg040md-network.conf || { echo "::error::TCP receive-buffer ceiling missing"; exit 1; }
grep -Fq 'net.ipv4.tcp_wmem = 4096 65536 16777216' files/etc/sysctl.d/99-xg040md-network.conf || { echo "::error::TCP send-buffer ceiling missing"; exit 1; }
grep -Fq 'net.core.netdev_max_backlog = 16384' files/etc/sysctl.d/99-xg040md-network.conf || { echo "::error::netdev backlog tuning missing"; exit 1; }
grep -Fq 'net.core.netdev_budget = 600' files/etc/sysctl.d/99-xg040md-network.conf || { echo "::error::netdev budget tuning missing"; exit 1; }
grep -Fq 'net.core.dev_weight = 128' files/etc/sysctl.d/99-xg040md-network.conf || { echo "::error::NAPI dev_weight tuning missing"; exit 1; }
grep -Fq 'vm.percpu_pagelist_high_fraction = 128' files/etc/sysctl.d/99-xg040md-network.conf || { echo "::error::per-CPU page-list tuning missing"; exit 1; }
grep -Fq 'priority -301' files/etc/nftables.d/30-xg040md-discovery-notrack.nft || { echo "::error::LAN discovery NOTRACK must run before conntrack"; exit 1; }
grep -Fq 'ip daddr 239.255.255.250 udp dport 1900 notrack' files/etc/nftables.d/30-xg040md-discovery-notrack.nft || { echo "::error::SSDP NOTRACK rule missing"; exit 1; }
grep -Fq 'udp dport 3702 notrack' files/etc/nftables.d/30-xg040md-discovery-notrack.nft || { echo "::error::WS-Discovery NOTRACK rule missing"; exit 1; }
grep -Fq '928-net-airoha-expose-PPE-bind-rate-threshold.patch' diy-part1.sh || { echo "::error::PPE bind-rate debugfs patch requirement missing"; exit 1; }
grep -Fq '930-net-airoha-fix-native-l2b-entry-layout.patch' diy-part1.sh || { echo "::error::AN7581 native L2B layout patch requirement missing"; exit 1; }
grep -Fq '980-revert-fraglist-gro-by-default.patch' diy-part1.sh || { echo "::error::multicast GRO safety patch requirement missing"; exit 1; }
grep -Fq '194-v7.2-net-airoha-add-LRO-offload-support.patch' diy-part1.sh || { echo "::error::Airoha LRO patch requirement missing"; exit 1; }
grep -Fq -- '--mode experimental' diy-part1.sh || { echo "::error::experimental dashboard mode is not selected"; exit 1; }
grep -Fq '/etc/airoha-npu-overclock.enabled' scripts/patch-airoha-npu-dashboard.py || { echo "::error::experimental PLL opt-in guard missing"; exit 1; }
grep -Fq '1500' scripts/patch-airoha-npu-dashboard.py || { echo "::error::experimental PLL ceiling missing"; exit 1; }
grep -Fq 'uci_persist_cpufreq() {' scripts/patch-airoha-npu-dashboard.py || { echo "::error::v1.3.1 cpufreq persistence integration missing"; exit 1; }
grep -Fq 'set_min_freq() {' scripts/patch-airoha-npu-dashboard.py || { echo "::error::v1.3.1 min-frequency integration missing"; exit 1; }
grep -Fq 'SKYHIGH_PATCH_NAME' diy-part1.sh || { echo "::error::SkyHigh SPI-NAND workaround is not staged"; exit 1; }
grep -Fq 'spinand_read_page_wait' patches/xg-040g-md/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch || { echo "::error::SkyHigh read-wait helper missing"; exit 1; }
grep -Fq 'spinand->id.data[0] == 0x01' patches/xg-040g-md/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch || { echo "::error::SkyHigh manufacturer-ID guard missing"; exit 1; }
grep -Fq 'msecs_to_jiffies(400)' patches/xg-040g-md/600-mtd-spinand-add-skyhigh-robust-read-workaround.patch || { echo "::error::SkyHigh bounded timeout missing"; exit 1; }
grep -Fq 'prepare-unblockneteasemusic.sh' diy-part1.sh || { echo "::error::diy-part1.sh must stage UnblockNeteaseMusic server and LuCI packages"; exit 1; }
grep -Fq 'UnblockNeteaseMusic luci-app-unblockneteasemusic' diy-part1.sh || { echo "::error::both UnblockNeteaseMusic packages must be indexed"; exit 1; }
grep -Fq 'luci-compat' scripts/prepare-unblockneteasemusic.sh || { echo "::error::Legacy Lua LuCI compatibility dependency handling is missing"; exit 1; }
grep -Fq 'SOURCE_COMMIT="14ce7c68f8576329f9fa41ea9288a0f03bfdbf45"' scripts/prepare-unblockneteasemusic.sh || { echo "::error::UnblockNeteaseMusic source commit pin changed"; exit 1; }

echo "[OK] XG-040G-MD repository checks passed."

