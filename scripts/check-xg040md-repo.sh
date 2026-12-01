#!/usr/bin/env bash
set -Eeuo pipefail
required_files=(
".github/workflows/build-ponwrt.yml"
".github/workflows/verify-xg040md.yml"
"configs/nokia_xg-040g-md-ubi.config"
"diy-part1.sh" "diy-part2.sh"
"scripts/check-xg040md-config.sh" "scripts/check-xg040md-repo.sh" "scripts/patch-airoha-npu-dashboard.py" "scripts/prepare-zerotier.sh"
"scripts/xg040md-runtime-check.sh" "scripts/xg040md-flash-info.sh" "scripts/prepare-nft-qos.sh" "scripts/xg040md-ppe-bind-rate.sh" "scripts/patch-hqos-package.py" "scripts/prepare-rtp2httpd.sh"
"files/etc/sysctl.d/99-xg040md-community-net.conf" "files/etc/nftables.d/30-xg040md-discovery-notrack.nft"
"files/etc/uci-defaults/99-xg040md-network-policy" "files/etc/hotplug.d/net/98-xg040md-lldp" "files/etc/init.d/xg040md-cpufreq"
"upstream.lock" "docs/XG-040G-MD.md" "patches/xg-040g-md/README.md" "patches/zerotier/0006-add-support-for-miniupnpc-2.2.8.patch"
)
for f in "${required_files[@]}"; do [ -f "$f" ] || { echo "::error::Missing $f"; exit 1; }; done
[ ! -e diy-part3.sh ] || { echo "::error::diy-part3.sh should be removed"; exit 1; }
bash -n diy-part1.sh diy-part2.sh scripts/check-xg040md-config.sh scripts/check-xg040md-repo.sh scripts/prepare-zerotier.sh scripts/prepare-nft-qos.sh
python3 -c 'compile(open("scripts/patch-airoha-npu-dashboard.py", encoding="utf-8").read(), "scripts/patch-airoha-npu-dashboard.py", "exec"); compile(open("scripts/patch-hqos-package.py", encoding="utf-8").read(), "scripts/patch-hqos-package.py", "exec")'
sh -n scripts/xg040md-runtime-check.sh scripts/xg040md-flash-info.sh scripts/xg040md-ppe-bind-rate.sh files/etc/uci-defaults/99-xg040md-network-policy files/etc/hotplug.d/net/98-xg040md-lldp files/etc/init.d/xg040md-cpufreq
bash -n scripts/prepare-rtp2httpd.sh
grep -q "nokia_xg-040g-md-ubi" .github/workflows/build-ponwrt.yml
grep -q "PONWRT_COMMIT" .github/workflows/build-ponwrt.yml
grep -Fq 'patch-airoha-npu-dashboard.py" --mode stable' diy-part1.sh || { echo "::error::diy-part1.sh must apply the stable NPU dashboard patch"; exit 1; }
grep -Fxq 'HQOS_REPO=https://github.com/coolsnowwolf/luci' upstream.lock || { echo "::error::HQoS repository pin is missing"; exit 1; }
grep -Fxq 'HQOS_COMMIT=0ad50b4efbd663fbba676971b7e67b6949209ed5' upstream.lock || { echo "::error::HQoS source commit pin is missing"; exit 1; }
grep -Fq 'kmod-airoha-an7581-ppe' scripts/patch-hqos-package.py || { echo "::error::HQoS BSP dependency patch missing"; exit 1; }
grep -Fxq 'AIROHA_NPU_UI_COMMIT=078003a6eba2bd26e0eb042395000eeba214a667' upstream.lock || { echo "::error::luci-app-airoha-npu must be pinned to reviewed v1.3.0 source"; exit 1; }
grep -Fxq 'LUCI_ZEROTIER_REPO=https://github.com/Ser9ei/luci-app-zerotier' upstream.lock || { echo "::error::Unexpected ZeroTier LuCI repository"; exit 1; }
grep -Fxq 'LUCI_ZEROTIER_TAG=v1.2.4' upstream.lock || { echo "::error::luci-app-zerotier must be pinned to v1.2.4"; exit 1; }
grep -Fxq 'LUCI_ZEROTIER_COMMIT=aa4d96c319adb11ff24b06a6a3945fa979fd9faf' upstream.lock || { echo "::error::Unexpected ZeroTier LuCI commit"; exit 1; }
grep -Fxq 'ZEROTIER_VERSION=1.14.2' upstream.lock || { echo "::error::ZeroTier daemon must be pinned to 1.14.2"; exit 1; }
grep -Fxq 'ZEROTIER_COMMIT=185a3a2c76e6bf1b1c0415871f43076638eb007c' upstream.lock || { echo "::error::Unexpected ZeroTier 1.14.2 source commit"; exit 1; }
grep -Fq 'git ls-remote "$ZEROTIER_REPO" "refs/tags/$ZEROTIER_VERSION"' scripts/prepare-zerotier.sh || { echo "::error::ZeroTier tag must resolve to the locked commit"; exit 1; }
grep -Fxq 'ZEROTIER_SHA256=c2f64339fccf5148a7af089b896678d655fbfccac52ddce7714314a59d7bddbb' upstream.lock || { echo "::error::Unexpected ZeroTier 1.14.2 source hash"; exit 1; }
grep -Fxq 'NFT_QOS_REPO=https://github.com/rosywrt/nft-qos' upstream.lock || { echo "::error::Unexpected nft-qos source repository"; exit 1; }
grep -Fxq 'NFT_QOS_COMMIT=2458d96e93964df4366cc01aa02a4b2296188eb6' upstream.lock || { echo "::error::Unexpected nft-qos source commit"; exit 1; }
grep -Fq 'prepare-nft-qos.sh' diy-part1.sh || { echo "::error::diy-part1.sh must prepare the pinned nft-qos packages"; exit 1; }
grep -Fq 'luci-app-nft-qos' diy-part1.sh || { echo "::error::luci-app-nft-qos must be installed from custom feed"; exit 1; }
grep -Fq "option limit_enable '0'" scripts/prepare-nft-qos.sh || { echo "::error::nft-qos must default to disabled rate limiting"; exit 1; }
grep -Fq 'prepare-zerotier.sh' diy-part1.sh || { echo "::error::diy-part1.sh must prepare the pinned ZeroTier packages"; exit 1; }
grep -Fq 'MINIUPNPC_API_VERSION < 18' patches/zerotier/0006-add-support-for-miniupnpc-2.2.8.patch || { echo "::error::ZeroTier 1.14.2 miniupnpc compatibility patch is missing"; exit 1; }
grep -Fq 'devmem_dec() {' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require the upstream Frame Engine safe-read fix"; exit 1; }
grep -Fq "tr -d" scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require JSON control-character escaping"; exit 1; }
grep -Fq 'a-zA-Z0-9' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require the expanded firmware-version parser"; exit 1; }
grep -Fq 'LUCI_NAME:=luci-app-airoha-npu' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require explicit feed package naming"; exit 1; }
grep -Fq '*cpu-die*|*cpu_die*' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require CPU-die temperature selection"; exit 1; }
grep -Fq '/lib/firmware/airoha/en7581_npu_rv32.bin' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require the driver firmware fallback"; exit 1; }
grep -Fq 'AIROHA_OC_MAX_MHZ=1400' scripts/patch-airoha-npu-dashboard.py || { echo "::error::AN7581 PLL policy ceiling must be 1400 MHz"; exit 1; }
grep -Fq 'CONFIG_BUSYBOX_CONFIG_DEVMEM=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::BusyBox devmem is required for Frame Engine/PLL register access"; exit 1; }
grep -Fq 'CONFIG_NET_AIROHA_FLOW_STATS=y' diy-part1.sh || { echo "::error::diy-part1.sh must enable flow stats in the AN7581 kernel config fragment"; exit 1; }
grep -Fq '928-net-airoha-expose-PPE-bind-rate-threshold.patch' diy-part1.sh || { echo "::error::PPE bind-rate debugfs patch must be required from the pinned source"; exit 1; }
grep -Fq '930-net-airoha-fix-native-l2b-entry-layout.patch' diy-part1.sh || { echo "::error::AN7581 native L2B layout fix must be required from the pinned source"; exit 1; }
grep -Fq '980-revert-fraglist-gro-by-default.patch' diy-part1.sh || { echo "::error::routed multicast fraglist-GRO safety patch must be required from the pinned source"; exit 1; }
grep -Fq '194-v7.2-net-airoha-add-LRO-offload-support.patch' diy-part1.sh || { echo "::error::Airoha hardware LRO support patch must be required from the pinned source"; exit 1; }
grep -Fq 'xg040md-ppe-bind-rate.sh' diy-part2.sh || { echo "::error::PPE bind-rate helper must be installed into the firmware"; exit 1; }
grep -Fq 'ethtool -k "$dev"' diy-part2.sh || { echo "::error::runtime diagnostics must report GRO/LRO feature state"; exit 1; }
grep -Fq '/sys/kernel/debug/ppe/bind_rate' diy-part2.sh || { echo "::error::runtime diagnostics must report PPE bind-rate state"; exit 1; }
grep -Fq 'ethtool -k "$dev"' scripts/xg040md-runtime-check.sh || { echo "::error::tracked runtime diagnostics must report GRO/LRO feature state"; exit 1; }
grep -Fq '/sys/kernel/debug/ppe/bind_rate' scripts/xg040md-runtime-check.sh || { echo "::error::tracked runtime diagnostics must report PPE bind-rate state"; exit 1; }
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
grep -Fq 'CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y' diy-part1.sh || { echo "::error::conservative cpufreq default is missing"; exit 1; }
grep -Fq 'luci-app-hqos' diy-part1.sh || { echo "::error::HQoS package staging is missing"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-app-hqos=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::HQoS is not selected"; exit 1; }
grep -Fq 'Reset Drop Baseline' scripts/patch-airoha-npu-dashboard.py || { echo "::error::PSE drop baseline UI missing"; exit 1; }
grep -Fq 'Reset Drop Baseline' scripts/patch-airoha-npu-dashboard.py || { echo "::error::PSE drop baseline UI missing"; exit 1; }
grep -Fq "set firewall.@defaults[0].flow_offloading='0'" files/etc/uci-defaults/99-xg040md-network-policy || { echo "::error::flow offloading default must be disabled"; exit 1; }
grep -Fq "set firewall.@defaults[0].flow_offloading_hw='0'" files/etc/uci-defaults/99-xg040md-network-policy || { echo "::error::hardware flow offloading default must be disabled"; exit 1; }
grep -Fq "set network.globals.packet_steering='0'" files/etc/uci-defaults/99-xg040md-network-policy || { echo "::error::packet steering default must be disabled"; exit 1; }
grep -Fq 'vm.percpu_pagelist_high_fraction = 128' files/etc/sysctl.d/99-xg040md-community-net.conf || { echo "::error::community VM tuning file is missing pagelist fraction"; exit 1; }
grep -Fq 'net.core.netdev_max_backlog = 16384' files/etc/sysctl.d/99-xg040md-community-net.conf || { echo "::error::community netdev backlog setting missing"; exit 1; }
grep -Fq 'net.ipv4.tcp_rmem = 4096 262144 16777216' files/etc/sysctl.d/99-xg040md-community-net.conf || { echo "::error::16 MiB TCP rmem ceiling missing"; exit 1; }
grep -Fq 'xg040md-ssdp-v4-notrack' files/etc/nftables.d/30-xg040md-discovery-notrack.nft || { echo "::error::SSDP NOTRACK rule missing"; exit 1; }
grep -Fq 'xg040md-wsd-v4-notrack' files/etc/nftables.d/30-xg040md-discovery-notrack.nft || { echo "::error::WSD NOTRACK rule missing"; exit 1; }
grep -Fxq 'RTP2HTTPD_REPO=https://github.com/stackia/rtp2httpd' upstream.lock || { echo "::error::rtp2httpd repository pin missing"; exit 1; }
grep -Fxq 'RTP2HTTPD_VERSION=3.17.2' upstream.lock || { echo "::error::rtp2httpd version pin missing"; exit 1; }
grep -Fxq 'RTP2HTTPD_COMMIT=a54b5ebfbfd7155054900e4dd6e88387053d2160' upstream.lock || { echo "::error::rtp2httpd commit pin missing"; exit 1; }
grep -Fq 'prepare-rtp2httpd.sh' diy-part1.sh || { echo "::error::rtp2httpd source staging missing"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_rtp2httpd=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::rtp2httpd daemon is not selected"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-app-rtp2httpd=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::rtp2httpd LuCI app is not selected"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-i18n-rtp2httpd-zh-cn=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::rtp2httpd Chinese translation is not selected"; exit 1; }
grep -Fq '# CONFIG_PACKAGE_msd_lite is not set' configs/nokia_xg-040g-md-ubi.config || { echo "::error::msd_lite must remain disabled"; exit 1; }
echo "[OK] XG-040G-MD repository checks passed."
