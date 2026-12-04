#!/usr/bin/env python3
"""Adapt the pinned HQoS app to the kernel interfaces available in this PonWrt pin."""
from pathlib import Path
import argparse

DEPENDENCY = " +TARGET_airoha_an7581:kmod-airoha-an7581-ppe"
QCA_DEPENDENCIES = (
    "LUCI_DEPENDS+=+TARGET_qualcommax_ipq53xx:kmod-qca-nss-ppe-qdisc-12 +TARGET_qualcommax_ipq53xx:kmod-qca-nss-ecm-12",
    "LUCI_DEPENDS+=+(TARGET_qualcommax_ipq50xx||TARGET_qualcommax_ipq60xx||TARGET_qualcommax_ipq807x):kmod-qca-nss-ecm-12",
)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--package", type=Path, required=True)
    package = parser.parse_args().package.resolve()
    makefile = package / "Makefile"
    backend = package / "root/usr/lib/lua/hqos/airoha.lua"
    if not makefile.is_file() or not backend.is_file():
        raise SystemExit("ERROR: unexpected pinned luci-app-hqos package layout")
    text = makefile.read_text(encoding="utf-8")
    if text.count(DEPENDENCY) != 1:
        raise SystemExit("ERROR: expected exactly one unavailable AN7581 BSP PPE kmod dependency")
    text = text.replace(DEPENDENCY, "", 1)
    for dependency in QCA_DEPENDENCIES:
        if text.count(dependency) != 1:
            raise SystemExit("ERROR: expected exactly one QCA-only HQoS dependency line")
        text = text.replace(dependency + "\\n", "", 1)
    if any(dep not in text for dep in ("tc-full", "kmod-ifb", "kmod-sched-flower")):
        raise SystemExit("ERROR: HQoS CPU/IFB backend dependencies are incomplete")
    if "kmod-qca-nss-" in text:
        raise SystemExit("ERROR: QCA NSS dependencies must not remain in the AN7581 HQoS package")
    makefile.write_text(text, encoding="utf-8")
    backend_text = backend.read_text(encoding="utf-8")
    if ("path = '/sys/bus/platform/devices/an7581-bsp-ppe.0.auto'" not in backend_text
            or "M.path .. '/hqos_clients'" not in backend_text
            or "M.path .. '/status'" not in backend_text):
        raise SystemExit("ERROR: HQoS Airoha backend probe changed; review before enabling hardware backend")
    print("[OK] HQoS CPU/IFB dependencies retained; missing BSP PPE kmod dependency removed")

if __name__ == "__main__":
    main()
