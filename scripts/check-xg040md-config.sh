#!/usr/bin/env bash
set -Eeuo pipefail
CONFIG="${1:-.config}"
[ -f "$CONFIG" ] || { echo "::error::config not found: $CONFIG"; exit 1; }
required=(
CONFIG_TARGET_airoha=y
CONFIG_TARGET_airoha_an7581=y
CONFIG_TARGET_DEVICE_airoha_an7581_DEVICE_nokia_xg-040g-md-ubi=y
CONFIG_PACKAGE_kmod-airoha-xpon=y
CONFIG_PACKAGE_kmod-airoha-pon-frontend=y
CONFIG_PACKAGE_airoha-pond=y
CONFIG_PACKAGE_airoha-ponctl=y
CONFIG_PACKAGE_luci-app-pon=y
CONFIG_PACKAGE_kmod-airoha-en7572=y
CONFIG_PACKAGE_airoha-en7581-npu-firmware=y
CONFIG_PACKAGE_kmod-phy-airoha-en8811h=y
CONFIG_PACKAGE_airoha-en8811h-firmware=y
CONFIG_PACKAGE_kmod-nft-core=y
CONFIG_PACKAGE_kmod-nft-nat=y
CONFIG_PACKAGE_kmod-nf-flow=y
CONFIG_PACKAGE_kmod-nft-offload=y
CONFIG_PACKAGE_kmod-ppp=y
CONFIG_PACKAGE_kmod-pppoe=y
CONFIG_PACKAGE_ppp=y
CONFIG_PACKAGE_ppp-mod-pppoe=y
CONFIG_PACKAGE_dnsmasq-full=y
CONFIG_PACKAGE_adguardhome=y
CONFIG_PACKAGE_luci-app-adguardhome=y
CONFIG_PACKAGE_zerotier=y
CONFIG_PACKAGE_luci-app-zerotier=y
CONFIG_PACKAGE_kmod-tun=y
CONFIG_PACKAGE_luci-app-airoha-npu=y
)
missing=()
for item in "${required[@]}"; do
  # Diffconfig lines may carry an inline human-readable comment after the value.
  grep -Eq "^$(printf '%s' "$item" | sed 's/[][(){}.^$*+?|\\]/\\&/g')([[:space:]]+#.*)?$" "$CONFIG" || missing+=("$item")
done
if (("${#missing[@]}")); then echo "::error::Missing required config:"; printf '  %s\n' "${missing[@]}"; exit 1; fi
proxy_re='^CONFIG_PACKAGE_(openclash|luci-app-openclash|dae|daed|luci-app-dae|honk|luci-app-honk|luci-app-passwall|luci-app-passwall2|luci-app-nikki)=(y|m)$'
if grep -Eq "$proxy_re" "$CONFIG"; then echo "::error::Proxy package selected"; grep -E "$proxy_re" "$CONFIG"; exit 1; fi
if grep -Eq '^CONFIG_PACKAGE_luci-app-smartdns=(y|m)$' "$CONFIG"; then echo "::error::SmartDNS conflicts with AdGuard Home"; exit 1; fi
echo "[OK] XG-040G-MD config checks passed."
echo "[NOTE] Package selection alone does not prove PPE hardware forwarding."
