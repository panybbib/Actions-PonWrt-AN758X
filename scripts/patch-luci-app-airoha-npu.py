#!/usr/bin/env python3
"""Correct AN7581 NPU core reporting in luci-app-airoha-npu.

AN7581 has 8 RISC-V network-processor cores. Counting watchdog IRQ lines
is not a reliable core count because IRQ registration is not a silicon
topology interface. Other SoCs retain the existing IRQ-derived fallback
until their NPU topology is independently verified.
"""
from pathlib import Path
import sys

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
target = root / "package/custom/luci-app-airoha-npu/root/usr/libexec/rpcd/luci.airoha_npu"
if not target.is_file():
    raise SystemExit(f"ERROR: missing Airoha NPU RPC backend: {target}")

source = target.read_text(encoding="utf-8")
old = '''\tlocal npu_cores offload_bound offload_total
\tnpu_cores=$(grep -c "airoha-npu-wdt" /proc/interrupts 2>/dev/null || true)
\toffload_bound=$(grep -c '^[0-9a-fA-F]' /sys/kernel/debug/ppe/bind 2>/dev/null || true)
\toffload_total=$(grep -c '^[0-9a-fA-F]' /sys/kernel/debug/ppe/entries 2>/dev/null || true)
\tnpu_cores=$(as_uint "${npu_cores:-0}")
'''
new = '''\tlocal npu_cores offload_bound offload_total
\t# AN7581 silicon contains eight RISC-V network-processor cores.
\t# Do not infer core count from watchdog IRQ lines: IRQ registration is
\t# an implementation detail and is not a hardware-topology interface.
\tcase "$soc" in
\t\ten7581) npu_cores=8 ;;
\t\t*)
\t\t\tnpu_cores=$(grep -c "airoha-npu-wdt" /proc/interrupts 2>/dev/null || true)
\t\t\tnpu_cores=$(as_uint "${npu_cores:-0}")
\t\t\t;;
\tesac
\toffload_bound=$(grep -c '^[0-9a-fA-F]' /sys/kernel/debug/ppe/bind 2>/dev/null || true)
\toffload_total=$(grep -c '^[0-9a-fA-F]' /sys/kernel/debug/ppe/entries 2>/dev/null || true)
'''
if source.count(old) != 1:
    raise SystemExit("ERROR: expected NPU core-count block was not found exactly once; upstream source may have changed")
updated = source.replace(old, new, 1)
target.write_text(updated, encoding="utf-8")
if 'en7581) npu_cores=8 ;;' not in updated:
    raise SystemExit("ERROR: AN7581 NPU core-count patch verification failed")
print("Patched luci-app-airoha-npu: AN7581 NPU core count is fixed at 8 RISC-V cores.")
