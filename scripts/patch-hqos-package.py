#!/usr/bin/env python3
"""Validate the pinned HQoS app while keeping CPU fallback and conditional BSP support."""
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


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--package", type=Path, required=True)
    package = parser.parse_args().package.resolve()
    makefile = package / "Makefile"
    backend = package / "root/usr/lib/lua/hqos/airoha.lua"
    cpu_backend = package / "root/usr/lib/lua/hqos/cpu.lua"
    manager = package / "root/usr/lib/lua/hqos/manager.lua"
    init = package / "root/etc/init.d/hqos"
    config = package / "root/etc/config/hqos"
    menu = package / "root/usr/share/luci/menu.d/luci-app-hqos.json"
    acl = package / "root/usr/share/rpcd/acl.d/luci-app-hqos.json"

    required = (makefile, backend, cpu_backend, manager, init, config, menu, acl)
    missing = [str(path.relative_to(package)) for path in required if not path.is_file()]
    if missing:
        raise SystemExit("ERROR: HQoS package files are missing: " + ", ".join(missing))

    text = makefile.read_text(encoding="utf-8")
    for dependency in CPU_DEPENDENCIES:
        if dependency not in text:
            raise SystemExit(f"ERROR: HQoS CPU/IFB dependency is missing: {dependency}")

    if text.count(BSP_GUARD) != 1:
        raise SystemExit(
            "ERROR: expected exactly one conditional AN7581 BSP PPE package guard; "
            "do not add an unconditional kmod dependency"
        )
    if text.count("kmod-airoha-an7581-ppe") != 1:
        raise SystemExit("ERROR: AN7581 BSP PPE dependency must appear only in its availability guard")

    # The QCA package is not part of this AN7581 build. Retain the upstream
    # guarded definitions only; absent QCA Makefiles keep them inactive.
    for token in ("kmod-qca-nss-ppe-qdisc-12", "kmod-qca-nss-ecm-12"):
        if token not in text:
            continue
        if "ifneq ($(wildcard $(TOPDIR)/package/qca/" not in text:
            raise SystemExit("ERROR: QCA HQoS dependencies must remain conditional on their package source")

    backend_text = backend.read_text(encoding="utf-8")
    for token in (
        "path = '/sys/bus/platform/devices/an7581-bsp-ppe.0.auto'",
        "M.path .. '/hqos_clients'",
        "M.path .. '/status'",
        "airoha%-hqos%-v1 max_clients=",
        "initialized=1 npu_ready=1",
        "admission=1 failed=0",
    ):
        if token not in backend_text:
            raise SystemExit(f"ERROR: Airoha HQoS backend contract changed: {token}")

    cpu_text = cpu_backend.read_text(encoding="utf-8")
    for token in ("type ifb", "htb", "flower skip_hw", "flags", "offload"):
        if token not in cpu_text:
            raise SystemExit(f"ERROR: CPU/IFB backend implementation is incomplete: {token}")
    if "flag=='offload'" not in cpu_text:
        raise SystemExit("ERROR: CPU backend must refuse hardware flowtable bypass")

    manager_text = manager.read_text(encoding="utf-8")
    if "else name='cpu' end" not in manager_text or "name=='auto'" not in manager_text:
        raise SystemExit("ERROR: HQoS auto backend must fall back to CPU when PPE is unavailable")

    config_text = config.read_text(encoding="utf-8")
    if not re.search(r"option enabled ['\"]0['\"]", config_text):
        raise SystemExit("ERROR: HQoS must remain disabled by default")
    if not re.search(r"option backend ['\"]auto['\"]", config_text):
        raise SystemExit("ERROR: HQoS default backend must be auto")

    print("[OK] HQoS LuCI/RPC files, CPU/IFB fallback and guarded BSP PPE dependency validated")
    return 0


if __name__ == "__main__":
    sys.exit(main())
