#!/usr/bin/env bash
set -Eeuo pipefail
CONFIG="${1:-.config}"
KERNEL_CONFIG="${2:-}"
[ -f "$CONFIG" ] || { echo "::error::config not found: $CONFIG"; exit 1; }

# Required XG-040G-MD / AN7581 platform, PON, routed networking and services.
# Keep this list aligned with configs/nokia_xg-040g-md-ubi.config.
required=(
CONFIG_TARGET_airoha=y
CONFIG_TARGET_airoha_an7581=y
CONFIG_TARGET_DEVICE_airoha_an7581_DEVICE_nokia_xg-040g-md-ubi=y
CONFIG_PACKAGE_kmod-airoha-xpon=y
CONFIG_PACKAGE_kmod-airoha-pon-frontend=y
CONFIG_PACKAGE_airoha-pond=y
CONFIG_PACKAGE_airoha-ponctl=y
CONFIG_PACKAGE_airoha-pon-debug=y
CONFIG_PACKAGE_luci-app-pon=y
CONFIG_PACKAGE_luci-app-pon-status=y
CONFIG_PACKAGE_luci-app-iptv=y
CONFIG_PACKAGE_kmod-airoha-en7572=y
CONFIG_PACKAGE_airoha-en7581-npu-firmware=y
CONFIG_PACKAGE_kmod-phy-airoha-en8811h=y
CONFIG_PACKAGE_airoha-en8811h-firmware=y
CONFIG_PACKAGE_kmod-nft-core=y
CONFIG_PACKAGE_kmod-nft-nat=y
CONFIG_PACKAGE_kmod-nft-fullcone=y
CONFIG_PACKAGE_kmod-nft-bridge=y
CONFIG_PACKAGE_kmod-nf-flow=y
CONFIG_PACKAGE_kmod-nft-offload=y
CONFIG_PACKAGE_kmod-ppp=y
CONFIG_PACKAGE_kmod-pppoe=y
CONFIG_PACKAGE_ppp=y
CONFIG_PACKAGE_ppp-mod-pppoe=y
CONFIG_PACKAGE_dnsmasq-full=y
CONFIG_PACKAGE_jsonfilter=y
CONFIG_PACKAGE_adguardhome=y
CONFIG_PACKAGE_luci-app-adguardhome=y
CONFIG_PACKAGE_zerotier=y
CONFIG_PACKAGE_luci-app-zerotier=y
CONFIG_PACKAGE_kmod-tun=y
CONFIG_PACKAGE_luci-app-airoha-npu=y
CONFIG_PACKAGE_luci-app-ramfree=y
CONFIG_PACKAGE_luci-i18n-ramfree-zh-cn=y
CONFIG_BUSYBOX_CONFIG_DEVMEM=y
CONFIG_KERNEL_DEVMEM=y
CONFIG_PACKAGE_luci-app-iptv=y
CONFIG_PACKAGE_rtp2httpd=y
CONFIG_PACKAGE_luci-app-rtp2httpd=y
CONFIG_PACKAGE_luci-i18n-rtp2httpd-zh-cn=y
CONFIG_PACKAGE_luci-i18n-iptv-zh-cn=y
CONFIG_PACKAGE_luci-app-autoreboot=y
CONFIG_PACKAGE_luci-app-hqos=y
CONFIG_PACKAGE_tc-full=y
CONFIG_PACKAGE_ip-full=y
CONFIG_PACKAGE_kmod-ifb=y
CONFIG_PACKAGE_kmod-sched-core=y
CONFIG_PACKAGE_kmod-sched-flower=y
CONFIG_PACKAGE_kmod-sched-connmark=y
CONFIG_PACKAGE_kmod-nft-connlimit=y
CONFIG_PACKAGE_conntrack=y
CONFIG_PACKAGE_nftables-json=y
CONFIG_PACKAGE_kmod-nft-netdev=y
CONFIG_PACKAGE_luci-compat=y
CONFIG_PACKAGE_luci-app-smartdns=y
CONFIG_PACKAGE_smartdns=y
CONFIG_PACKAGE_luci-app-pppoe-relay=y
CONFIG_PACKAGE_luci-i18n-pppoe-relay-zh-cn=y
CONFIG_PACKAGE_rp-pppoe-common=y
CONFIG_PACKAGE_rp-pppoe-relay=y
CONFIG_PACKAGE_luci-app-watchcat=y
CONFIG_PACKAGE_watchcat=y
)

missing=()
for item in "${required[@]}"; do
  # Diffconfig lines may carry an inline human-readable comment after the value.
  grep -Eq "^$item([[:space:]]+#.*)?$" "$CONFIG" || missing+=("$item")
done
if (("${#missing[@]}")); then
  echo "::error::Missing required config:"
  printf '  %s\n' "${missing[@]}"
  exit 1
fi

# nft-qos is intentionally disabled; HQoS is the supported QoS implementation.
disabled=(
  CONFIG_PACKAGE_luci-app-nft-qos
  CONFIG_PACKAGE_nft-qos
  CONFIG_PACKAGE_luci-i18n-nft-qos-zh-cn
)
for symbol in "${disabled[@]}"; do
  if grep -Eq "^${symbol}=(y|m)$" "$CONFIG"; then
    echo "::error::Disabled package unexpectedly selected: ${symbol}"
    exit 1
  fi
done

# Nokia XG-040G-MD is wired-only: reject wireless drivers, AP daemons,
# radio tools and MAC80211 feature toggles in the resolved build config.
# libiwinfo/rpcd-mod-iwinfo are not rejected: LuCI's network/RPC dependency
# graph may still use their APIs without a physical radio.
wireless_forbidden_re='^CONFIG_PACKAGE_(kmod-(mac80211|cfg80211|mt76[^=]*)|wpad[^=]*|hostapd[^=]*|wireless-regdb|iw|iwinfo|znxt-zn515-mt7916-eeprom|MAC80211_(DEBUGFS|MESH))=(y|m)  [ -f "$KERNEL_CONFIG" ] || { echo "::error::kernel config fragment not found: $KERNEL_CONFIG"; exit 1; }
  kernel_required=(
    CONFIG_NET_AIROHA=y
    CONFIG_NET_AIROHA_NPU=y
    CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y
  )
  kernel_missing=()
  for item in "${kernel_required[@]}"; do
    grep -Fxq "$item" "$KERNEL_CONFIG" || kernel_missing+=("$item")
  done
  if (("${#kernel_missing[@]}")); then
    echo "::error::Missing required AN7581 kernel config:"
    printf '  %s\n' "${kernel_missing[@]}"
    exit 1
  fi
  grep -Fxq '# CONFIG_NET_AIROHA_FLOW_STATS is not set' "$KERNEL_CONFIG" || {
    echo "::error::Optional NET_AIROHA_FLOW_STATS must remain disabled for this experimental PPE test."
    exit 1
  }
  echo "[OK] AN7581 Ethernet/NPU drivers selected; optional flow-stat counters disabled."
fi

proxy_re='^CONFIG_PACKAGE_(openclash|luci-app-openclash|dae|daed|luci-app-dae|honk|luci-app-honk|luci-app-passwall|luci-app-passwall2|luci-app-nikki)=(y|m)$'
if grep -Eq "$proxy_re" "$CONFIG"; then
  echo "::error::Proxy package selected"
  grep -E "$proxy_re" "$CONFIG"
  exit 1
fi


for p in momo luci-app-momo sing-box samba4 wsdd2 luci-app-samba4 msd_lite luci-app-msd_lite; do
  if grep -qE "^CONFIG_PACKAGE_${p}=(y|m)$" "$CONFIG"; then
    echo "::error::Unexpected optional service selected: $p"
    exit 1
  fi
done

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_CONFIG="$SCRIPT_DIR/../configs/nokia_xg-040g-md-ubi.config"
[ -f "$PROFILE_CONFIG" ] || { echo "::error::profile config not found: $PROFILE_CONFIG"; exit 1; }
# EIP93/cryptodev are deliberately excluded from this AN7581 profile:
# the userspace-consumer regulator path is used instead, avoiding the experimental
# EIP93 crypto driver and its OpenSSL devcrypto integration.
for symbol in \
  CONFIG_PACKAGE_kmod-crypto-hw-eip93 \
  CONFIG_PACKAGE_kmod-cryptodev \
  CONFIG_PACKAGE_libopenssl-devcrypto; do
  if grep -Eq "^(${symbol}=y|${symbol}=m)$" "$PROFILE_CONFIG"; then
    echo "::error::Unsupported crypto package selected in profile config: ${symbol}"
    exit 1
  fi
done

echo "[OK] XG-040G-MD config checks passed."
echo "[OK] luci-app-iptv and nft bridge support are selected."
echo "[NOTE] luci-app-iptv provides configuration UI; ISP-specific VLAN, IGMP proxy and multicast behavior still require runtime configuration and testing."
echo "[NOTE] SmartDNS and AdGuard Home are both installed; configure distinct listen addresses/ports before enabling both."
echo "[NOTE] HQoS retains CPU/IFB fallback; Airoha HTB/ETS is a separate runtime-gated candidate. Validate driver, QDMA allocation and MAC classifiers independently for download and upload. Unsupported directions fall back to CPU/IFB."
echo "[NOTE] Package selection alone does not prove PPE hardware forwarding."

if grep -Eq "$wireless_forbidden_re" "$CONFIG"; then
  echo "::error::Wireless-only package/feature unexpectedly selected for wired XG-040G-MD:"
  grep -En "$wireless_forbidden_re" "$CONFIG"
  exit 1
fi

if [ -n "$KERNEL_CONFIG" ]; then
  [ -f "$KERNEL_CONFIG" ] || { echo "::error::kernel config fragment not found: $KERNEL_CONFIG"; exit 1; }
  kernel_required=(
    CONFIG_NET_AIROHA=y
    CONFIG_NET_AIROHA_NPU=y
    CONFIG_CPU_FREQ_DEFAULT_GOV_CONSERVATIVE=y
  )
  kernel_missing=()
  for item in "${kernel_required[@]}"; do
    grep -Fxq "$item" "$KERNEL_CONFIG" || kernel_missing+=("$item")
  done
  if (("${#kernel_missing[@]}")); then
    echo "::error::Missing required AN7581 kernel config:"
    printf '  %s\n' "${kernel_missing[@]}"
    exit 1
  fi
  grep -Fxq '# CONFIG_NET_AIROHA_FLOW_STATS is not set' "$KERNEL_CONFIG" || {
    echo "::error::Optional NET_AIROHA_FLOW_STATS must remain disabled for this experimental PPE test."
    exit 1
  }
  echo "[OK] AN7581 Ethernet/NPU drivers selected; optional flow-stat counters disabled."
fi

proxy_re='^CONFIG_PACKAGE_(openclash|luci-app-openclash|dae|daed|luci-app-dae|honk|luci-app-honk|luci-app-passwall|luci-app-passwall2|luci-app-nikki)=(y|m)$'
if grep -Eq "$proxy_re" "$CONFIG"; then
  echo "::error::Proxy package selected"
  grep -E "$proxy_re" "$CONFIG"
  exit 1
fi


for p in momo luci-app-momo sing-box samba4 wsdd2 luci-app-samba4 msd_lite luci-app-msd_lite; do
  if grep -qE "^CONFIG_PACKAGE_${p}=(y|m)$" "$CONFIG"; then
    echo "::error::Unexpected optional service selected: $p"
    exit 1
  fi
done

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROFILE_CONFIG="$SCRIPT_DIR/../configs/nokia_xg-040g-md-ubi.config"
[ -f "$PROFILE_CONFIG" ] || { echo "::error::profile config not found: $PROFILE_CONFIG"; exit 1; }
# EIP93/cryptodev are deliberately excluded from this AN7581 profile:
# the userspace-consumer regulator path is used instead, avoiding the experimental
# EIP93 crypto driver and its OpenSSL devcrypto integration.
for symbol in \
  CONFIG_PACKAGE_kmod-crypto-hw-eip93 \
  CONFIG_PACKAGE_kmod-cryptodev \
  CONFIG_PACKAGE_libopenssl-devcrypto; do
  if grep -Eq "^(${symbol}=y|${symbol}=m)$" "$PROFILE_CONFIG"; then
    echo "::error::Unsupported crypto package selected in profile config: ${symbol}"
    exit 1
  fi
done

echo "[OK] XG-040G-MD config checks passed."
echo "[OK] luci-app-iptv and nft bridge support are selected."
echo "[NOTE] luci-app-iptv provides configuration UI; ISP-specific VLAN, IGMP proxy and multicast behavior still require runtime configuration and testing."
echo "[NOTE] SmartDNS and AdGuard Home are both installed; configure distinct listen addresses/ports before enabling both."
echo "[NOTE] HQoS retains CPU/IFB fallback; Airoha HTB/ETS is a separate runtime-gated candidate. Validate driver, QDMA allocation and MAC classifiers independently for download and upload. Unsupported directions fall back to CPU/IFB."
echo "[NOTE] Package selection alone does not prove PPE hardware forwarding."
