#!/usr/bin/env python3
"""Report NPU cores and firmware from the Airoha driver sysfs attributes.

Watchdog IRQ registrations are not used as a proxy for accelerator core topology.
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
new = '''\tlocal npu_cores=0 offload_bound offload_total
\t# Read core count and firmware from the bound NPU driver's sysfs attributes.
\tif [ -n "${npu_device:-}" ]; then
\t\tlocal npu_sysfs="$npu_driver_path/$npu_device"
\t\tif [ -r "$npu_sysfs/num_cores" ]; then
\t\t\tnpu_cores=$(as_uint "$(cat "$npu_sysfs/num_cores" 2>/dev/null || true)")
\t\tfi
\t\tif [ -r "$npu_sysfs/fw_version" ]; then
\t\t\tnpu_ver=$(cat "$npu_sysfs/fw_version" 2>/dev/null || echo "${npu_ver:-Unknown}")
\t\t\t[ -n "$npu_ver" ] || npu_ver="Unknown"
\t\tfi
\tfi
\toffload_bound=$(grep -c '^[0-9a-fA-F]' /sys/kernel/debug/ppe/bind 2>/dev/null || true)
\toffload_total=$(grep -c '^[0-9a-fA-F]' /sys/kernel/debug/ppe/entries 2>/dev/null || true)
'''
if source.count(old) != 1:
    raise SystemExit("ERROR: expected NPU core-count block was not found exactly once; upstream source may have changed")
updated = source.replace(old, new, 1)
target.write_text(updated, encoding="utf-8")
if '$npu_sysfs/num_cores' not in updated or '$npu_sysfs/fw_version' not in updated:
    raise SystemExit("ERROR: NPU driver sysfs reader verification failed")

js_target = root / "package/custom/luci-app-airoha-npu/htdocs/luci-static/resources/view/airoha_npu/status.js"
if not js_target.is_file():
    raise SystemExit(f"ERROR: missing Airoha NPU status view: {js_target}")
js_source = js_target.read_text(encoding="utf-8")
old_label = "_('Firmware / Clock / Cores')"
new_label = "_('Firmware / Clock / NPU Cores (driver-reported)')"
if js_source.count(old_label) != 1:
    raise SystemExit("ERROR: expected NPU metric label was not found exactly once")
js_source = js_source.replace(old_label, new_label, 1)
old_js = "_('%s | %s | %d cores').format(st.npu_version||_('N/A'), st.npu_clock?(st.npu_clock/1e6).toFixed(0)+' MHz':_('N/A'), st.npu_cores||0)"
new_js = "_('%s | %s | %s cores').format(st.npu_version||_('N/A'), st.npu_clock?(st.npu_clock/1e6).toFixed(0)+' MHz':_('N/A'), st.npu_cores > 0 ? String(st.npu_cores) : _('N/A'))"
if js_source.count(old_js) != 1:
    raise SystemExit("ERROR: expected NPU core display expression was not found exactly once")
js_target.write_text(js_source.replace(old_js, new_js, 1), encoding="utf-8")
po_target = root / "package/custom/luci-app-airoha-npu/po/zh_Hans/luci-app-airoha-npu.po"
if not po_target.is_file():
    raise SystemExit(f"ERROR: missing Airoha NPU Simplified Chinese catalog: {po_target}")
po_text = po_target.read_text(encoding="utf-8")
po_text, label_count = __import__("re").subn(
    r'(?m)^msgid "Firmware / Clock / Cores"\\nmsgstr ".*"print("Patched luci-app-airoha-npu: driver-reported NPU cores/firmware; missing values show N/A.")
,
    'msgid "Firmware / Clock / NPU Cores (driver-reported)"\\nmsgstr "固件 / 时钟 / NPU 核心数（驱动报告）"',
    po_text,
    count=1
)
if label_count != 1:
    raise SystemExit("ERROR: expected original NPU metric label translation was not found")
po_text, value_count = __import__("re").subn(
    r'(?m)^msgid "%s \\| %s \\| %d cores"\\nmsgstr ".*"print("Patched luci-app-airoha-npu: driver-reported NPU cores/firmware; missing values show N/A.")
,
    'msgid "%s | %s | %s cores"\\nmsgstr "%s | %s | %s 个核心"',
    po_text,
    count=1
)
if value_count != 1:
    raise SystemExit("ERROR: expected original NPU core value translation was not found")
po_target.write_text(po_text, encoding="utf-8")
print("Patched luci-app-airoha-npu: driver-reported NPU cores/firmware; missing values show N/A.")
