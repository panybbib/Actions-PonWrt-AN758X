#!/usr/bin/env python3
"""Harden Nokia XG-040G-MD UBI upgrades and enable required UBI/NVMEM support.

This patch is intentionally scoped to the ImmortalWrt AN7581 source tree:
- check the Nokia MD UBI base volumes before sysupgrade;
- preserve all other boards' upgrade paths;
- enable UBI Fastmap support and the U-Boot environment NVMEM provider.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import sys

HELPER = """airoha_require_ubi_layout()
{
\tlocal ubidev volume fip_volume

\tubidev="$(nand_find_ubi ubi)"
\t[ -n "$ubidev" ] || {
\t\techo "UBI is not initialized; create the base volumes from U-Boot recovery."
\t\treturn 1
\t}

\tfor volume in fip ubootenv ubootenv2 "$@"; do
\t\tif ! nand_find_volume "$ubidev" "$volume" >/dev/null; then
\t\t\techo "UBI base volume $volume is missing; repair the layout from U-Boot recovery."
\t\t\treturn 1
\t\tfi
\tdone

\tfip_volume="$(nand_find_volume "$ubidev" fip)"
\t[ -n "$fip_volume" ] && [ -r "/sys/class/ubi/$fip_volume/data_bytes" ] || {
\t\techo "Unable to inspect the fip volume; refusing sysupgrade."
\t\treturn 1
\t}
\t[ "$(cat "/sys/class/ubi/$fip_volume/data_bytes")" -gt 0 ] || {
\t\techo "The fip volume does not contain BL31/U-Boot; install the boot chain first."
\t\treturn 1
\t}
}
"""

OLD_UPGRADE = """\t\tgemtek,w1700k-ubi|\\
\t\tnokia,xg-040g-md-ubi|\\
\t\tquantum,q1000k-ubi)
\t\t\tfit_do_upgrade "$1"
\t\t\t;;"""

NEW_UPGRADE = """\t\tgemtek,w1700k-ubi|\\
\t\tquantum,q1000k-ubi)
\t\t\tfit_do_upgrade "$1"
\t\t\t;;
\t\tnokia,xg-040g-md-ubi)
\t\t\tairoha_require_ubi_layout bosa ri && fit_do_upgrade "$1"
\t\t\t;;"""

def patch_platform(path: Path) -> None:
    text = path.read_text(encoding="utf-8")
    if "airoha_require_ubi_layout()" not in text:
        anchor = "platform_check_image() {"
        if text.count(anchor) != 1:
            raise SystemExit(f"{path}: expected exactly one platform_check_image() anchor")
        text = text.replace(anchor, HELPER + "\n" + anchor, 1)
    elif HELPER not in text:
        # Do not silently accept a conflicting/partial helper implementation.
        raise SystemExit(f"{path}: airoha_require_ubi_layout() exists but differs from reviewed implementation")

    if OLD_UPGRADE in text:
        text = text.replace(OLD_UPGRADE, NEW_UPGRADE, 1)
    elif NEW_UPGRADE not in text:
        raise SystemExit(f"{path}: expected Nokia MD UBI upgrade case not found")

    if text.count("airoha_require_ubi_layout()") != 1:
        raise SystemExit(f"{path}: duplicate UBI layout helper")
    if text.count("airoha_require_ubi_layout bosa ri && fit_do_upgrade \"$1\"") != 1:
        raise SystemExit(f"{path}: Nokia MD UBI guard missing or duplicated")
    # Other UBI profiles retain their upstream FIT upgrade path.
    if "gemtek,w1700k-ubi|" not in text or "quantum,q1000k-ubi)" not in text:
        raise SystemExit(f"{path}: non-Nokia UBI upgrade path was unexpectedly changed")
    path.write_text(text, encoding="utf-8")

def set_config(path: Path, symbol: str, value: str) -> None:
    text = path.read_text(encoding="utf-8")
    import re
    pattern = re.compile(rf"^(?:{re.escape(symbol)}=.*|# {re.escape(symbol)} is not set)$", re.M)
    matches = list(pattern.finditer(text))
    if len(matches) > 1:
        raise SystemExit(f"{path}: duplicate {symbol} entries")
    line = f"{symbol}={value}"
    if matches:
        text = pattern.sub(line, text, count=1)
    else:
        text = text.rstrip() + "\n" + line + "\n"
    if len(list(pattern.finditer(text))) != 1 or line not in text.splitlines():
        raise SystemExit(f"{path}: failed to set {symbol}")
    path.write_text(text, encoding="utf-8")

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default=".", help="ImmortalWrt source root")
    args = parser.parse_args()
    root = Path(args.source).resolve()
    platform = root / "target/linux/airoha/an7581/base-files/lib/upgrade/platform.sh"
    kernel_config = root / "target/linux/airoha/an7581/config-6.18"
    for path in (platform, kernel_config):
        if not path.is_file():
            raise SystemExit(f"missing required ImmortalWrt file: {path}")
    patch_platform(platform)
    set_config(kernel_config, "CONFIG_MTD_UBI_FASTMAP", "y")
    set_config(kernel_config, "CONFIG_NVMEM_U_BOOT_ENV", "y")
    set_config(kernel_config, "CONFIG_NVMEM_LAYOUT_U_BOOT_ENV", "y")
    print("[OK] Nokia XG-040G-MD UBI upgrade guard and Fastmap/U-Boot NVMEM kernel options applied.")
    return 0

if __name__ == "__main__":
    sys.exit(main())
