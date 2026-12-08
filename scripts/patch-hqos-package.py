#!/usr/bin/env python3
"""Validate HQoS CPU fallback and conditional AN7581 BSP support."""
from pathlib import Path
import argparse
import re
import sys

CPU_DEPENDENCIES = ("nftables-json", "kmod-nft-connlimit", "tc-full", "ip-full", "kmod-ifb",
                    "kmod-sched-core", "kmod-sched-flower", "kmod-sched-connmark", "conntrack")
BSP_GUARD = """ifneq ($(shell grep -q '^define KernelPackage/airoha-an7581-ppe$$' $(TOPDIR)/package/kernel/linux/modules/netdevices.mk && echo y),)
LUCI_DEPENDS+=+TARGET_airoha_an7581:kmod-airoha-an7581-ppe
endif"""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--package", type=Path, required=True)
    package = parser.parse_args().package.resolve()
    paths = {
        "makefile": package / "Makefile",
        "airoha": package / "root/usr/lib/lua/hqos/airoha.lua",
        "cpu": package / "root/usr/lib/lua/hqos/cpu.lua",
        "manager": package / "root/usr/lib/lua/hqos/manager.lua",
        "config": package / "root/etc/config/hqos",
    }
    missing = [str(p.relative_to(package)) for p in paths.values() if not p.is_file()]
    if missing:
        raise SystemExit("ERROR: HQoS files missing: " + ", ".join(missing))
    makefile = paths["makefile"].read_text(encoding="utf-8")
    for dep in CPU_DEPENDENCIES:
        if dep not in makefile:
            raise SystemExit(f"ERROR: HQoS CPU/IFB dependency missing: {dep}")
    if makefile.count(BSP_GUARD) != 1 or makefile.count("kmod-airoha-an7581-ppe") != 1:
        raise SystemExit("ERROR: BSP PPE dependency must only exist inside package-source availability guard")
    airoha = paths["airoha"].read_text(encoding="utf-8")
    for token in ("an7581-bsp-ppe.0.auto", "M.path .. '/hqos_clients'", "M.path .. '/status'",
                  "airoha%-hqos%-v1 max_clients=", "initialized=1 npu_ready=1", "admission=1 failed=0"):
        if token not in airoha:
            raise SystemExit(f"ERROR: HQoS Airoha backend interface changed: {token}")
    cpu = paths["cpu"].read_text(encoding="utf-8")
    for token in ("type ifb", "htb", "flower skip_hw", "flag=='offload'"):
        if token not in cpu:
            raise SystemExit(f"ERROR: HQoS CPU/IFB implementation incomplete: {token}")
    manager = paths["manager"].read_text(encoding="utf-8")
    if "name=='auto'" not in manager or "else name='cpu' end" not in manager:
        raise SystemExit("ERROR: auto backend must fall back to CPU when no PPE backend is detected")
    config = paths["config"].read_text(encoding="utf-8")
    if not re.search(r"option enabled ['\"]0['\"]", config):
        raise SystemExit("ERROR: HQoS must be disabled by default")
    if not re.search(r"option backend ['\"]auto['\"]", config):
        raise SystemExit("ERROR: HQoS default backend must be auto")
    print("[OK] HQoS CPU/IFB fallback and guarded AN7581 BSP dependency validated")
    return 0


if __name__ == "__main__":
    sys.exit(main())
