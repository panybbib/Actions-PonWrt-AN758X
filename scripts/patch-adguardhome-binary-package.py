#!/usr/bin/env python3
"""Keep the AdGuardHome binary package, but remove its conflicting lowercase service/config."""

from pathlib import Path
import sys

if len(sys.argv) != 2:
    raise SystemExit("usage: patch-adguardhome-binary-package.py <adguardhome-package-Makefile>")

path = Path(sys.argv[1])
if not path.is_file():
    raise SystemExit(f"[AdGuardHome] binary package Makefile not found: {path}")

text = path.read_text(encoding="utf-8")

def remove_once(source: str, old: str, label: str) -> str:
    count = source.count(old)
    if count == 0:
        return source
    if count != 1:
        raise SystemExit(f"[AdGuardHome] {label}: expected one source block, found {count}")
    print(f"[AdGuardHome] Removed {label}")
    return source.replace(old, "", 1)

# Keep the YAML conffile declaration, but do not register the lowercase UCI config.
text = remove_once(
    text,
    "/etc/config/adguardhome\n",
    "lowercase /etc/config/adguardhome conffile",
)

# Keep the binary, capabilities, sysctl tuning and package metadata. Remove only
# the legacy package-owned config, init script and first-boot migration script.
text = remove_once(
    text,
    "\t$(INSTALL_DIR) $(1)/etc/config\n\t$(INSTALL_CONF) ./files/adguardhome.conf $(1)/etc/config/adguardhome\n\n",
    "lowercase UCI config installation",
)
text = remove_once(
    text,
    "\t$(INSTALL_DIR) $(1)/etc/init.d\n\t$(INSTALL_BIN) ./files/adguardhome.init $(1)/etc/init.d/adguardhome\n\n",
    "lowercase init script installation",
)
text = remove_once(
    text,
    "\t$(INSTALL_DIR) $(1)/etc/uci-defaults\n\t$(INSTALL_BIN) ./files/adguardhome.defaults $(1)/etc/uci-defaults/adguardhome\n",
    "lowercase UCI defaults migration script",
)

required = [
    "define Package/adguardhome/install",
    "$(call GoPackage/Package/Install/Bin,$(1))",
    "./files/adguardhome.json",
    "./files/adguardhome.sysctl",
]
for marker in required:
    if marker not in text:
        raise SystemExit(f"[AdGuardHome] unexpected binary package recipe; required marker missing: {marker}")

for forbidden in [
    "/etc/config/adguardhome",
    "/etc/init.d/adguardhome",
    "/etc/uci-defaults/adguardhome",
    "./files/adguardhome.conf",
    "./files/adguardhome.init",
    "./files/adguardhome.defaults",
]:
    if forbidden in text:
        raise SystemExit(f"[AdGuardHome] lowercase legacy install reference remains: {forbidden}")

path.write_text(text, encoding="utf-8")
print("[AdGuardHome] Verified: binary package retained; lowercase config/init/defaults are not installed")
