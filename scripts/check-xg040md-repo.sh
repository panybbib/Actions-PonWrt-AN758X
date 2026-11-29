#!/usr/bin/env bash
set -Eeuo pipefail
required_files=(
".github/workflows/build-ponwrt.yml"
".github/workflows/verify-xg040md.yml"
"configs/nokia_xg-040g-md-ubi.config"
"diy-part1.sh" "diy-part2.sh"
"scripts/check-xg040md-config.sh" "scripts/check-xg040md-repo.sh"
"scripts/xg040md-runtime-check.sh" "scripts/xg040md-flash-info.sh"
"upstream.lock" "docs/XG-040G-MD.md" "patches/xg-040g-md/README.md"
)
for f in "${required_files[@]}"; do [ -f "$f" ] || { echo "::error::Missing $f"; exit 1; }; done
[ ! -e diy-part3.sh ] || { echo "::error::diy-part3.sh should be removed"; exit 1; }
bash -n diy-part1.sh diy-part2.sh scripts/check-xg040md-config.sh scripts/check-xg040md-repo.sh
sh -n scripts/xg040md-runtime-check.sh scripts/xg040md-flash-info.sh
grep -q "nokia_xg-040g-md-ubi" .github/workflows/build-ponwrt.yml
grep -q "PONWRT_COMMIT" .github/workflows/build-ponwrt.yml
grep -Fq 'CONFIG_NET_AIROHA_FLOW_STATS=y' diy-part1.sh || { echo "::error::diy-part1.sh must enable flow stats in the AN7581 kernel config fragment"; exit 1; }
! grep -q '^CONFIG_KERNEL_NET_AIROHA_FLOW_STATS=' configs/nokia_xg-040g-md-ubi.config || { echo "::error::Do not use unsupported top-level CONFIG_KERNEL_NET_AIROHA_FLOW_STATS"; exit 1; }
! grep -q "DIY_P3_SH" .github/workflows/build-ponwrt.yml
! grep -q "QiuSimons/luci-app-dae" diy-part1.sh
! grep -q "QiuSimons/luci-app-honk" diy-part1.sh
! grep -q "vernesong/OpenClash" diy-part1.sh
! grep -q "CONFIG_CRYPTO_DEV_EIP93=m" .github/workflows/build-ponwrt.yml
echo "[OK] XG-040G-MD repository checks passed."
