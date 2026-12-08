#!/usr/bin/env python3
"""Adapt and validate the exact openwrt-25.12 luci-app-hqos tree for AN7581."""
from pathlib import Path
import argparse
import re
import sys

CPU_DEPENDENCIES = (
    "nftables-json",
    "kmod-nft-connlimit",
    "tc-full",
    "ip-full",
    "kmod-ifb",
    "kmod-sched-core",
    "kmod-sched-flower",
    "kmod-sched-connmark",
    "conntrack",
)
ORIGINAL_BSP_GUARD = """ifneq ($(shell grep -q '^define KernelPackage/airoha-an7581-ppe$$' $(TOPDIR)/package/kernel/linux/modules/netdevices.mk && echo y),)
LUCI_DEPENDS+=+TARGET_airoha_an7581:kmod-airoha-an7581-ppe
endif"""
BSP_GUARD = """# Detect the optional AN7581 BSP PPE module in any installed source feed.
# QWRT/vendor feeds may define the package outside the upstream netdevices.mk.
HQOS_AN7581_PPE_SOURCES := $(shell grep -RIlE --include=Makefile --include='*.mk' '^[[:space:]]*define[[:space:]]+(KernelPackage/airoha-an7581-ppe|Package/kmod-airoha-an7581-ppe)$$' $(TOPDIR)/package $(TOPDIR)/feeds $(TOPDIR)/target 2>/dev/null)
SCAN_DEPS += $(HQOS_AN7581_PPE_SOURCES)
ifneq ($(strip $(HQOS_AN7581_PPE_SOURCES)),)
LUCI_DEPENDS+=+TARGET_airoha_an7581:kmod-airoha-an7581-ppe
endif"""
REQUIRED_FILES = (
    "Makefile",
    "htdocs/luci-static/resources/hqos.js",
    "htdocs/luci-static/resources/view/hqos.js",
    "po/zh_Hans/hqos.po",
    "root/etc/config/hqos",
    "root/etc/hotplug.d/iface/95-hqos",
    "root/etc/init.d/hqos",
    "root/usr/lib/lua/hqos/airoha.lua",
    "root/usr/lib/lua/hqos/cpu.lua",
    "root/usr/lib/lua/hqos/interface.lua",
    "root/usr/lib/lua/hqos/manager.lua",
    "root/usr/lib/lua/hqos/mtk.lua",
    "root/usr/lib/lua/hqos/qca.lua",
    "root/usr/lib/lua/hqos/uplink.lua",
    "root/usr/libexec/rpcd/hqos",
    "root/usr/sbin/hqos",
    "root/usr/share/luci/menu.d/luci-app-hqos.json",
    "root/usr/share/rpcd/acl.d/luci-app-hqos.json",
)


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit("ERROR: " + message)


def adapt_driver_discovery(makefile_path: Path) -> str:
    text = makefile_path.read_text(encoding="utf-8")
    old_count = text.count(ORIGINAL_BSP_GUARD)
    new_count = text.count(BSP_GUARD)

    if old_count == 1 and new_count == 0:
        text = text.replace(ORIGINAL_BSP_GUARD, BSP_GUARD, 1)
        makefile_path.write_text(text, encoding="utf-8")
        print("[OK] HQoS: broadened AN7581 BSP driver discovery to package/feeds/target")
    elif old_count == 0 and new_count == 1:
        print("[OK] HQoS: external-feed AN7581 BSP driver discovery already applied")
    else:
        raise SystemExit(
            "ERROR: unexpected upstream AN7581 BSP dependency guard "
            f"(upstream={old_count}, adapted={new_count})"
        )
    return text


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--package", type=Path, required=True)
    package = parser.parse_args().package.resolve()

    missing = [rel for rel in REQUIRED_FILES if not (package / rel).is_file()]
    require(not missing, "openwrt-25.12 HQoS source tree is incomplete: " + ", ".join(missing))

    makefile_path = package / "Makefile"
    makefile = adapt_driver_discovery(makefile_path)
    for dependency in CPU_DEPENDENCIES:
        require(dependency in makefile, f"HQoS CPU/IFB package dependency is missing: {dependency}")
    require("SCAN_DEPS = $(TOPDIR)/package/kernel/linux/modules/netdevices.mk" in makefile,
            "HQoS upstream SCAN_DEPS base must remain intact")
    require(makefile.count(BSP_GUARD) == 1,
            "expected one dynamic AN7581 BSP PPE package discovery block")
    require(ORIGINAL_BSP_GUARD not in makefile,
            "HQoS Makefile must not be limited to netdevices.mk")
    require("$(TOPDIR)/package $(TOPDIR)/feeds $(TOPDIR)/target" in BSP_GUARD,
            "AN7581 BSP discovery must include package, installed feeds and target sources")
    require("KernelPackage/airoha-an7581-ppe" in BSP_GUARD and
            "Package/kmod-airoha-an7581-ppe" in BSP_GUARD,
            "AN7581 BSP discovery must accept KernelPackage and Package declarations")
    require("TARGET_airoha_an7581:kmod-airoha-an7581-ppe" in BSP_GUARD,
            "AN7581 target-qualified BSP package dependency changed")

    # QCA support remains conditional on the corresponding package source.
    for package_path, dependency in (
        ("qca-nss-ppe-12", "kmod-qca-nss-ppe-qdisc-12"),
        ("qca-nss-ecm-12", "kmod-qca-nss-ecm-12"),
    ):
        if dependency in makefile:
            require(f"$(TOPDIR)/package/qca/{package_path}/Makefile" in makefile,
                    f"{dependency} must be guarded by its package source")

    airoha = (package / "root/usr/lib/lua/hqos/airoha.lua").read_text(encoding="utf-8")
    for token in (
        "path = '/sys/bus/platform/devices/an7581-bsp-ppe.0.auto'",
        "M.path .. '/hqos_clients'",
        "M.path .. '/status'",
        "airoha%-hqos%-v1 max_clients=",
        "initialized=1 npu_ready=1",
        "admission=1 failed=0",
    ):
        require(token in airoha, f"AN7581 BSP HQoS backend contract changed: {token}")

    cpu = (package / "root/usr/lib/lua/hqos/cpu.lua").read_text(encoding="utf-8")
    for token in ("type ifb", "flower skip_hw", "mirred egress redirect", "flag=='offload'"):
        require(token in cpu, f"CPU/IFB backend contract changed: {token}")
    require("function M.ready()" in cpu and "function M.apply(clients,s)" in cpu,
            "CPU backend must probe forwarding mode and program IFB shaping")

    manager = (package / "root/usr/lib/lua/hqos/manager.lua").read_text(encoding="utf-8")
    for token in ("name=='auto'", "backends['airoha-ppe'].probe()", "else name='cpu' end"):
        require(token in manager, f"HQoS backend selection/fallback changed: {token}")

    config = (package / "root/etc/config/hqos").read_text(encoding="utf-8")
    require(re.search(r"option enabled ['\"]0['\"]", config) is not None,
            "HQoS must remain disabled by default")
    require(re.search(r"option backend ['\"]auto['\"]", config) is not None,
            "HQoS default backend must remain auto")

    print("[OK] openwrt-25.12 HQoS validated: LuCI/RPC, optional external AN7581 BSP driver, CPU/IFB fallback")
    return 0


if __name__ == "__main__":
    sys.exit(main())
