#!/usr/bin/env bash
set -Eeuo pipefail
required_files=(
".github/workflows/build-ponwrt.yml"
".github/workflows/verify-xg040md.yml"
"configs/nokia_xg-040g-md-ubi.config"
"diy-part1.sh" "diy-part2.sh"
"scripts/check-xg040md-config.sh" "scripts/check-xg040md-repo.sh" "scripts/patch-airoha-npu-dashboard.py" "scripts/patch-hqos-package.py" "scripts/hqos-airoha-tc.lua" "scripts/prepare-zerotier.sh"
"scripts/xg040md-runtime-check.sh" "scripts/xg040md-flash-info.sh" "scripts/prepare-rtp2httpd.sh" "scripts/fix-kconfig-recursive-deps.py"
"files/etc/uci-defaults/99-xg040md-network-policy" "files/etc/hotplug.d/net/98-xg040md-lldp" "files/etc/sysctl.d/99-xg040md-network.conf" "files/etc/nftables.d/30-xg040md-discovery-notrack.nft"
"files/etc/init.d/xg040md-cpufreq" "files/usr/sbin/xg040md-ppe-bind-rate.sh"
"upstream.lock" "docs/XG-040G-MD.md" "patches/xg-040g-md/README.md" "patches/zerotier/0006-add-support-for-miniupnpc-2.2.8.patch"
)
for f in "${required_files[@]}"; do [ -f "$f" ] || { echo "::error::Missing $f"; exit 1; }; done
[ ! -e diy-part3.sh ] || { echo "::error::diy-part3.sh should be removed"; exit 1; }
bash -n diy-part1.sh diy-part2.sh scripts/check-xg040md-config.sh scripts/check-xg040md-repo.sh scripts/prepare-zerotier.sh scripts/prepare-rtp2httpd.sh
python3 -m py_compile scripts/patch-airoha-npu-dashboard.py scripts/patch-hqos-package.py scripts/fix-kconfig-recursive-deps.py
sh -n scripts/xg040md-runtime-check.sh scripts/xg040md-flash-info.sh files/etc/uci-defaults/99-xg040md-network-policy files/etc/hotplug.d/net/98-xg040md-lldp files/etc/init.d/xg040md-cpufreq files/usr/sbin/xg040md-ppe-bind-rate.sh
grep -q "nokia_xg-040g-md-ubi" .github/workflows/build-ponwrt.yml
grep -q "PONWRT_COMMIT" .github/workflows/build-ponwrt.yml
grep -Fq 'patch-airoha-npu-dashboard.py" --mode stable' diy-part1.sh || { echo "::error::diy-part1.sh must apply the stable NPU dashboard patch"; exit 1; }
grep -Fxq 'HQOS_REPO=https://github.com/coolsnowwolf/luci' upstream.lock || { echo "::error::HQoS repository pin is missing"; exit 1; }
grep -Fxq 'HQOS_COMMIT=aa40a0548aa587a67f3750e729bfaad47c158bdd' upstream.lock || { echo "::error::HQoS source commit pin is missing"; exit 1; }
grep -Fq 'strip_private_bsp_guard' scripts/patch-hqos-package.py || { echo "::error::HQoS must strip the closed-source PPE dependency"; exit 1; }
grep -Fq 'require("kmod-airoha-an7581-ppe" not in makefile' scripts/patch-hqos-package.py || { echo "::error::HQoS patcher must reject the private PPE package dependency"; exit 1; }
grep -Fq 'airoha_tc.lua' scripts/patch-hqos-package.py || { echo "::error::HQoS patcher must stage the open-source Airoha TC backend"; exit 1; }
grep -Fq 'htb default 1 offload' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha TC backend must request HTB hardware offload"; exit 1; }
grep -Fq 'ets bands 8' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha TC backend must validate ETS"; exit 1; }
grep -Fq 'skip_sw' scripts/hqos-airoha-tc.lua || { echo "::error::Airoha MAC classifier must be hardware-only"; exit 1; }
grep -Fq 'Airoha TC upload MAC offload is not verified' scripts/hqos-airoha-tc.lua || { echo "::error::Unsupported upload MAC direction must fail closed"; exit 1; }
grep -Fq 'hardware_flowtable_offload() ~= false' scripts/patch-hqos-package.py || { echo "::error::CPU/IFB status must detect re-enabled hardware flow offload"; exit 1; }
grep -Fxq 'AIROHA_NPU_UI_COMMIT=a4a1f20a01718f9cda99ffbba0095866ff2c7772' upstream.lock || { echo "::error::luci-app-airoha-npu must be pinned to reviewed v1.3.1 release 2 source"; exit 1; }
grep -Fxq 'AIROHA_AN7581_REFERENCE_COMMIT=f3c09fa03243b697a74cc2e2acf0b4dbd53ece65' upstream.lock || { echo "::error::AN7581 reference source pin is missing"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-app-ramfree=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::RAMFree app must be selected"; exit 1; }
grep -Fq 'CONFIG_PACKAGE_luci-i18n-ramfree-zh-cn=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::RAMFree zh-cn translation must be selected"; exit 1; }
grep -Fxq 'LUCI_ZEROTIER_REPO=https://github.com/Ser9ei/luci-app-zerotier' upstream.lock || { echo "::error::Unexpected ZeroTier LuCI repository"; exit 1; }
grep -Fxq 'LUCI_ZEROTIER_TAG=v1.2.4' upstream.lock || { echo "::error::luci-app-zerotier must be pinned to v1.2.4"; exit 1; }
grep -Fxq 'LUCI_ZEROTIER_COMMIT=aa4d96c319adb11ff24b06a6a3945fa979fd9faf' upstream.lock || { echo "::error::Unexpected ZeroTier LuCI commit"; exit 1; }
grep -Fxq 'ZEROTIER_VERSION=1.14.2' upstream.lock || { echo "::error::ZeroTier daemon must be pinned to 1.14.2"; exit 1; }
grep -Fxq 'ZEROTIER_COMMIT=185a3a2c76e6bf1b1c0415871f43076638eb007c' upstream.lock || { echo "::error::Unexpected ZeroTier 1.14.2 source commit"; exit 1; }
grep -Fq 'git ls-remote "$ZEROTIER_REPO" "refs/tags/$ZEROTIER_VERSION"' scripts/prepare-zerotier.sh || { echo "::error::ZeroTier tag must resolve to the locked commit"; exit 1; }
grep -Fxq 'ZEROTIER_SHA256=c2f64339fccf5148a7af089b896678d655fbfccac52ddce7714314a59d7bddbb' upstream.lock || { echo "::error::Unexpected ZeroTier 1.14.2 source hash"; exit 1; }
! grep -Eq 'prepare-nft-qos|nft-qos|luci-app-nft-qos' diy-part1.sh || { echo "::error::Disabled nft-qos must not be staged, installed or indexed"; exit 1; }
! grep -Fq 'NFT_QOS_' upstream.lock || { echo "::error::Retired nft-qos source pins must be removed"; exit 1; }
grep -Fq 'prepare-zerotier.sh' diy-part1.sh || { echo "::error::diy-part1.sh must prepare the pinned ZeroTier packages"; exit 1; }
grep -Fq 'MINIUPNPC_API_VERSION < 18' patches/zerotier/0006-add-support-for-miniupnpc-2.2.8.patch || { echo "::error::ZeroTier 1.14.2 miniupnpc compatibility patch is missing"; exit 1; }
grep -Fq 'devmem_dec() {' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require the upstream Frame Engine safe-read fix"; exit 1; }
grep -Fq "tr -d" scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require JSON control-character escaping"; exit 1; }
grep -Fq 'a-zA-Z0-9' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require the expanded firmware-version parser"; exit 1; }
grep -Fq 'LUCI_NAME:=luci-app-airoha-npu' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require explicit feed package naming"; exit 1; }
grep -Fq '*cpu-die*|*cpu_die*' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require CPU-die temperature selection"; exit 1; }
grep -Fq '/lib/firmware/airoha/en7581_npu_rv32.bin' scripts/patch-airoha-npu-dashboard.py || { echo "::error::NPU patcher must require the driver firmware fallback"; exit 1; }
grep -Fq 'AIROHA_OC_MAX_MHZ=1400' scripts/patch-airoha-npu-dashboard.py || grep -Fq '("1500" if mode == "experimental" else "1400")' scripts/patch-airoha-npu-dashboard.py || { echo "::error::AN7581 stable PLL policy ceiling must be 1400 MHz"; exit 1; }
grep -Fq 'CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y' diy-part1.sh || { echo "::error::conservative cpufreq default patch is missing"; exit 1; }
grep -Fq 'CONFIG_BUSYBOX_CONFIG_DEVMEM=y' configs/nokia_xg-040g-md-ubi.config || { echo "::error::BusyBox devmem is required for Frame Engine/PLL register access"; exit 1; }
grep -Fq 'CONFIG_NET_AIROHA_FLOW_STATS=y' diy-part1.sh || { echo "::error::diy-part1.sh must enable flow stats in the AN7581 kernel config fragment"; exit 1; }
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
for key in flow_offloading flow_offloading_hw; do
  grep -Fq "set firewall.@defaults[0].${key}='0'" files/etc/uci-defaults/99-xg040md-network-policy || { echo "::error::${key} must default to disabled"; exit 1; }
done
grep -Fq "set network.globals.packet_steering='0'" files/etc/uci-defaults/99-xg040md-network-policy || { echo "::error::packet steering must default to disabled"; exit 1; }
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
! grep -Eqi 'prepare-unblockneteasemusic|UnblockNeteaseMusic|luci-app-unblockneteasemusic' diy-part1.sh || { echo "::error::UBNM must remain excluded from the default firmware"; exit 1; }

echo "[OK] XG-040G-MD repository checks passed."

