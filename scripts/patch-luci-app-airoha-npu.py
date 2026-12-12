#!/usr/bin/env python3
"""Patch luci-app-airoha-npu to report driver-exposed NPU topology.

The NPU core count and firmware version come from the bound driver's sysfs
attributes. Watchdog IRQ registrations are not used as a proxy for core count.
"""
from pathlib import Path
import re
import sys

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
package = root / "package/custom/luci-app-airoha-npu"
backend_path = package / "root/usr/libexec/rpcd/luci.airoha_npu"
js_path = package / "htdocs/luci-static/resources/view/airoha_npu/status.js"
po_path = package / "po/zh_Hans/luci-app-airoha-npu.po"

for path in (backend_path, js_path, po_path):
    if not path.is_file():
        raise SystemExit(f"ERROR: missing Airoha NPU package file: {path}")

backend = backend_path.read_text(encoding="utf-8")
old_backend = '''\tlocal npu_cores offload_bound offload_total
\tnpu_cores=$(grep -c "airoha-npu-wdt" /proc/interrupts 2>/dev/null || true)
\toffload_bound=$(grep -c '^[0-9a-fA-F]' /sys/kernel/debug/ppe/bind 2>/dev/null || true)
\toffload_total=$(grep -c '^[0-9a-fA-F]' /sys/kernel/debug/ppe/entries 2>/dev/null || true)
\tnpu_cores=$(as_uint "${npu_cores:-0}")
'''
new_backend = '''\tlocal npu_cores=0 offload_bound offload_total
\t# Read NPU core count and firmware from the bound driver's sysfs attributes.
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
if backend.count(old_backend) != 1:
    raise SystemExit("ERROR: expected original IRQ-derived NPU core block was not found exactly once")
backend = backend.replace(old_backend, new_backend, 1)
if '$npu_sysfs/num_cores' not in backend or '$npu_sysfs/fw_version' not in backend:
    raise SystemExit("ERROR: NPU driver sysfs reader verification failed")

js = js_path.read_text(encoding="utf-8")
old_label = "_('Firmware / Clock / Cores')"
new_label = "_('Firmware / Clock / NPU Cores (driver-reported)')"
if js.count(old_label) != 1:
    raise SystemExit("ERROR: expected NPU metric label was not found exactly once")
js = js.replace(old_label, new_label, 1)

old_js = "_('%s | %s | %d cores').format(st.npu_version||_('N/A'), st.npu_clock?(st.npu_clock/1e6).toFixed(0)+' MHz':_('N/A'), st.npu_cores||0)"
new_js = "_('%s | %s | %s cores').format(st.npu_version||_('N/A'), st.npu_clock?(st.npu_clock/1e6).toFixed(0)+' MHz':_('N/A'), st.npu_cores > 0 ? String(st.npu_cores) : _('N/A'))"
if js.count(old_js) != 1:
    raise SystemExit("ERROR: expected NPU core display expression was not found exactly once")
js = js.replace(old_js, new_js, 1)

po = po_path.read_text(encoding="utf-8")
old_label_msgid = 'msgid "Firmware / Clock / Cores"'
new_label_msgid = 'msgid "Firmware / Clock / NPU Cores (driver-reported)"'
old_label_msgstr = 'msgstr "固件 / 时钟 / 核心"'
new_label_msgstr = 'msgstr "固件 / 时钟 / NPU 核心数（驱动报告）"'
old_value_msgid = 'msgid "%s | %s | %d cores"'
new_value_msgid = 'msgid "%s | %s | %s cores"'
old_value_msgstr = 'msgstr "%s | %s | %d 核"'
new_value_msgstr = 'msgstr "%s | %s | %s 个核心"'
for old_text, label in (
    (old_label_msgid, "label msgid"),
    (old_label_msgstr, "label msgstr"),
    (old_value_msgid, "value msgid"),
    (old_value_msgstr, "value msgstr")
):
    if po.count(old_text) != 1:
        raise SystemExit(f"ERROR: expected original NPU {label} was not found exactly once")
po = po.replace(old_label_msgid, new_label_msgid, 1)
po = po.replace(old_label_msgstr, new_label_msgstr, 1)
po = po.replace(old_value_msgid, new_value_msgid, 1)
po = po.replace(old_value_msgstr, new_value_msgstr, 1)

# Upstream v1.3.1 release 2 uses "SoC Status" as the menu gettext key.
# Keep the project wording consistent with the XG-040G-MD profile.
if 'msgid "SoC Status"' in po:
    po, menu_title_count = re.subn(
        r'(?m)^msgid "SoC Status"\\nmsgstr ".*"js_path.write_text(js, encoding="utf-8")
po_path.write_text(po, encoding="utf-8")
print("Patched luci-app-airoha-npu: dynamic driver-reported NPU cores and firmware; unavailable core count displays N/A.")
,
        'msgid "SoC Status"\\nmsgstr "主控芯片状态"',
        po,
        count=1
    )
    if menu_title_count != 1:
        raise SystemExit("ERROR: could not normalize SoC Status Chinese translation")
else:
    raise SystemExit("ERROR: upstream SoC Status translation key is missing")

backend_path.write_text(backend, encoding="utf-8")
js_path.write_text(js, encoding="utf-8")
po_path.write_text(po, encoding="utf-8")
print("Patched luci-app-airoha-npu: dynamic driver-reported NPU cores and firmware; unavailable core count displays N/A.")
