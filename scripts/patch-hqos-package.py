#!/usr/bin/env python3
"""Validate the exact openwrt-25.12 luci-app-hqos tree for AN7581 integration."""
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
BSP_GUARD = """ifneq ($(shell grep -q '^define KernelPackage/airoha-an7581-ppe$$' $(TOPDIR)/package/kernel/linux/modules/netdevices.mk && echo y),)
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


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--package", type=Path, required=True)
    package = parser.parse_args().package.resolve()

    missing = [rel for rel in REQUIRED_FILES if not (package / rel).is_file()]
    require(not missing, "openwrt-25.12 HQoS source tree is incomplete: " + ", ".join(missing))

    makefile = (package / "Makefile").read_text(encoding="utf-8")
    for dependency in CPU_DEPENDENCIES:
        require(dependency in makefile, f"HQoS CPU/IFB package dependency is missing: {dependency}")
    require("SCAN_DEPS = $(TOPDIR)/package/kernel/linux/modules/netdevices.mk" in makefile,
            "HQoS Makefile must rescan the kernel module definitions")
    require(makefile.count(BSP_GUARD) == 1,
            "expected one conditional AN7581 BSP PPE package guard")
    require(makefile.count("kmod-airoha-an7581-ppe") == 1,
            "AN7581 BSP PPE dependency must appear only inside its availability guard")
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

    print("[OK] Latest openwrt-25.12 HQoS tree validated: LuCI/RPC, AN7581 guard, CPU/IFB fallback")
    return 0


if __name__ == "__main__":
    sys.exit(main())
