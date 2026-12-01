#!/usr/bin/env python3
"""Apply XG-040G-MD policy and telemetry additions to pinned upstream luci-app-airoha-npu v1.3.0."""
from pathlib import Path
import argparse
import json
import re

def die(message):
    raise SystemExit("ERROR: " + message)

def once(text, old, new, label):
    count = text.count(old)
    if count != 1:
        die(label + ": expected one match, found " + str(count))
    return text.replace(old, new, 1)

def sub_once(text, pattern, replacement, label, flags=0):
    updated, count = re.subn(pattern, replacement, text, count=1, flags=flags)
    if count != 1:
        die(label + ": expected one regex match, found " + str(count))
    return updated

def patch(package, mode):
    backend_path = package / "root/usr/libexec/rpcd/luci.airoha_npu"
    acl_path = package / "root/usr/share/rpcd/acl.d/luci-app-airoha-npu.json"
    js_path = package / "htdocs/luci-static/resources/view/airoha_npu/status.js"
    makefile_path = package / "Makefile"
    menu_path = package / "root/usr/share/luci/menu.d/luci-app-airoha-npu.json"
    po_source_path = package / "po/zh_Hans/luci-app-airoha-npu.po"
    po_target_path = package / "po/zh_Hans/airoha-npu.po"
    for path in (backend_path, acl_path, js_path, makefile_path, menu_path, po_source_path):
        if not path.is_file():
            die("missing upstream v1.3.0 file: " + str(path))

    backend = backend_path.read_text(encoding="utf-8")
    acl_text = acl_path.read_text(encoding="utf-8")
    js = js_path.read_text(encoding="utf-8")
    makefile = makefile_path.read_text(encoding="utf-8")

    if "XG-040G-MD telemetry and PLL policy" in backend:
        die("dashboard policy patch already applied")
    if "PKG_VERSION:=1.3.0" not in makefile:
        die("expected luci-app-airoha-npu v1.3.0; update upstream lock and review the patcher")
    # Require the latest upstream v1.3.0 resilience fixes; do not regress them.
    if "devmem_dec() {" not in backend:
        die("upstream Frame Engine safe-read fallback is missing; update the NPU source pin")
    if "tr -d '\\001-\\037'" not in backend:
        die("upstream JSON control-character escaping fix is missing; update the NPU source pin")
    if "a-zA-Z0-9" not in backend:
        die("upstream NPU firmware version parser fix is missing; update the NPU source pin")
    if "LUCI_NAME:=luci-app-airoha-npu" not in makefile:
        die("upstream feed package-name fix is missing; update the NPU source pin")
    if "*cpu-die*|*cpu_die*" not in backend:
        die("upstream CPU-die temperature-selection fix is missing; update the NPU source pin")
    if "/lib/firmware/airoha/en7581_npu_rv32.bin" not in backend:
        die("upstream driver firmware fallback path is missing; update the NPU source pin")

    # Pin the product's direct PLL register policy. Do not permit an rpcd
    # environment override to raise the ceiling above 1450 MHz.
    backend = sub_once(
        backend,
        r'(?m)^:.*AIROHA_OC_MAX_MHZ.*1600.*$',
        "# XG-040G-MD policy ceiling; deliberately not environment-overridable.\nAIROHA_OC_MAX_MHZ=1450",
        "backend PLL ceiling"
    )
    backend = once(
        backend,
        '\tif [ "$target_mhz" -lt "$AIROHA_OC_MIN_MHZ" ] || [ "$target_mhz" -gt "$AIROHA_OC_MAX_MHZ" ]; then',
        '\tcase "$target_mhz" in\n'
        '\t\t""|*[!0-9]*) echo \'{"error":"freq_mhz must be an integer"}\'; return ;;\n'
        '\tesac\n'
        '\tif [ "$target_mhz" -lt "$AIROHA_OC_MIN_MHZ" ] || [ "$target_mhz" -gt "$AIROHA_OC_MAX_MHZ" ]; then',
        "backend integer and range validation"
    )

    backend = once(
        backend,
        '\t# Same split as cpu_freq_config_posdiv[] in ATF.\n\tif [ "$target_mhz" -lt 1000 ]; then',
        '\t# Reject values the PCW/POSDIV register encoding cannot represent exactly.\n'
        '\tif [ "$target_mhz" -lt 1000 ] && [ $((target_mhz % 25)) -ne 0 ]; then\n'
        '\t\techo \'{"error":"below 1000 MHz, PLL frequencies must use 25 MHz steps"}\'; return\n'
        '\tfi\n'
        '\tif [ "$target_mhz" -ge 1000 ] && [ $((target_mhz % 50)) -ne 0 ]; then\n'
        '\t\techo \'{"error":"1000 MHz and above, PLL frequencies must use 50 MHz steps"}\'; return\n'
        '\tfi\n'
        '\t# Same split as cpu_freq_config_posdiv[] in ATF.\n\tif [ "$target_mhz" -lt 1000 ]; then',
        "PLL representable frequency steps"
    )

    # The IRQ handler name is a watchdog IRQ label, not a count of NPU cores.
    if backend.count("npu_cores") != 3:
        die("unexpected upstream NPU metric layout")
    backend = backend.replace("npu_cores", "npu_wdt_irq_lines")
    backend = backend.replace(
        "# Airoha SoC Status RPC backend for LuCI (NPU + CPU + Overclock)",
        "# Airoha SoC Status RPC backend for LuCI (XG-040G-MD telemetry and PLL policy)",
        1
    )

    # Upstream v1.3.0 already removed direct /dev/mem file permissions from
    # the ACL. Keep the root-owned ubus methods but reject a regression here.
    acl = json.loads(acl_text)
    app_acl = acl.get("luci-app-airoha-npu")
    if not isinstance(app_acl, dict):
        die("unexpected rpcd ACL structure")
    if "/dev/mem" in acl_text or "file" in app_acl.get("read", {}) or "file" in app_acl.get("write", {}):
        die("upstream ACL unexpectedly grants direct file access; review before use")
    methods = app_acl.get("write", {}).get("ubus", {}).get("luci.airoha_npu", [])
    if "setOverclock" not in methods:
        die("upstream ACL does not expose the intended setOverclock ubus method")
    app_acl["description"] = "Grant access to Airoha SoC status and cpufreq/PLL controls"
    acl_path.write_text(json.dumps(acl, ensure_ascii=False, indent="\t") + "\n", encoding="utf-8")

    backend = once(
        backend,
        '\tif [ "${actual:-0}" -eq 0 ]; then\n'
        '\t\tpll_restore\n'
        '\t\techo \'{"error":"could not read back the new frequency; registers restored"}\'\n'
        '\t\treturn\n'
        '\tfi\n',
        '\tif [ "${actual:-0}" -eq 0 ]; then\n'
        '\t\tpll_restore\n'
        '\t\techo \'{"error":"could not read back the new frequency; registers restored"}\'\n'
        '\t\treturn\n'
        '\tfi\n'
        '\tif [ "$actual" -ne "$target_mhz" ]; then\n'
        '\t\tpll_restore\n'
        '\t\techo \'{"error":"PLL readback did not match requested frequency; registers restored"}\'\n'
        '\t\treturn\n'
        '\tfi\n',
        "exact PLL frequency readback"
    )

    # Frontend uses the backend-reported bounds, but independently clamp the
    # displayed maximum to 1450 MHz so a future config/env change cannot
    # accidentally expose a larger UI range.
    js = once(js, "ocMax = parseInt(ocMax) || 1600;", "ocMax = Math.min(parseInt(ocMax) || 1450, 1450);", "frontend PLL maximum")
    js = once(js, "_('Firmware / Clock / Cores')", "_('Firmware / Clock / WDT IRQ lines')", "frontend NPU metric label")
    js = once(js, "_('%s | %s | %d cores').format(st.npu_version||_('N/A'), st.npu_clock?(st.npu_clock/1e6).toFixed(0)+' MHz':_('N/A'), st.npu_cores||0)",
                 "_('%s | %s | %d WDT IRQ lines').format(st.npu_version||_('N/A'), st.npu_clock?(st.npu_clock/1e6).toFixed(0)+' MHz':_('N/A'), st.npu_wdt_irq_lines||0)",
                 "frontend NPU metric value")

    # Keep the upstream gettext key; the Chinese msgstr is supplied by the zh_Hans catalog.

    # Compute per-second rates from cumulative 32-bit hardware packet counters.
    # A high-to-low transition close to the 32-bit boundary is treated as wrap;
    # other decreases indicate reset/reload and suppress that sample's rate.
    rate_helpers = r'''
function counterRate(current, previous, elapsedMs) {
	if (elapsedMs <= 0) return null;
	var cv = Number(current), pv = Number(previous);
	if (!isFinite(cv) || !isFinite(pv)) return null;
	var c = cv >>> 0, p = pv >>> 0, delta;
	if (c >= p) delta = c - p;
	else if (p >= 0xF0000000 && c <= 0x0FFFFFFF)
		delta = (0x100000000 - p) + c;
	else
		return null;
	return delta * 1000 / elapsedMs;
}
function gaugeRate(current, previous, elapsedMs) {
	if (elapsedMs <= 0) return null;
	var c = Number(current), p = Number(previous);
	if (!isFinite(c) || !isFinite(p)) return null;
	return (c - p) * 1000 / elapsedMs;
}
function fmtRate(value) {
	return value === null || value === undefined ? '—' : fmtK(Math.round(Math.max(0, value))) + '/s';
}
function fmtSignedRate(value) {
	if (value === null || value === undefined) return '—';
	var n = Math.round(value);
	return (n > 0 ? '+' : '') + fmtK(Math.abs(n)) + '/s';
}
function buildFeRates(fe, previousFe, st, previousSt, elapsedMs) {
	var result = { ppe: {} };
	['gdm1', 'gdm2', 'gdm4'].forEach(function(key) {
		var cur = fe[key] || {}, old = previousFe[key] || {};
		result[key] = {
			tx: counterRate(cur.tx, old.tx, elapsedMs),
			rx: counterRate(cur.rx, old.rx, elapsedMs),
			tx_drop: counterRate(cur.tx_drop, old.tx_drop, elapsedMs),
			rx_drop: counterRate(cur.rx_drop, old.rx_drop, elapsedMs)
		};
	});
	['cdm1', 'cdm2'].forEach(function(key) {
		var cur = fe[key] || {}, old = previousFe[key] || {};
		result[key] = {
			rx_cpu: counterRate(cur.rx_cpu, old.rx_cpu, elapsedMs),
			rx_hwf: counterRate(cur.rx_hwf, old.rx_hwf, elapsedMs),
			rx_cpu_drop: counterRate(cur.rx_cpu_drop, old.rx_cpu_drop, elapsedMs),
			rx_hwf_drop: counterRate(cur.rx_hwf_drop, old.rx_hwf_drop, elapsedMs)
		};
	});
	// PPE bound/total are occupancy gauges, not packet counters.
	result.ppe.bound = gaugeRate(st.offload_bound, previousSt.offload_bound, elapsedMs);
	result.ppe.total = gaugeRate(st.offload_total, previousSt.offload_total, elapsedMs);
	return result;
}
'''
    js = once(js, "\n/* ── Frame Engine Diagram (NPU, PPE flows, PSE queues) ── */",
              "\n" + rate_helpers + "\n/* ── Frame Engine Diagram (NPU, PPE flows, PSE queues) ── */",
              "rate helper insertion")
    js = once(js, "function renderFeDiagram(fe, st) {", "function renderFeDiagram(fe, st, rates) {", "Frame Engine rate argument")

    gdm_start = js.find("\tfunction gdmCard(")
    gdm_end = js.find("\n\t// Helper: CDM offload bar", gdm_start)
    if gdm_start < 0 or gdm_end < 0:
        die("upstream GDM card function not found")
    gdm = js[gdm_start:gdm_end]
    gdm = once(gdm, "\t\tvar d = fe[key] || {};\n",
               "\t\tvar d = fe[key] || {};\n\t\tvar r = rates && rates[key] || {};\n",
               "GDM rate source")
    gdm = once(
        gdm,
        "E('span', { 'class': 'airoha-npu-muted' }, _('RX')), E('span', { 'class': 'airoha-npu-text', 'style': 'text-align:right' }, fmtK(d.rx))",
        "E('span', { 'class': 'airoha-npu-muted' }, _('RX')), E('span', { 'class': 'airoha-npu-text', 'style': 'text-align:right' }, fmtK(d.rx)),\n"
        "\t\t\t\tE('span', { 'class': 'airoha-npu-muted' }, _('TX/s')), E('span', { 'class': 'airoha-npu-text', 'style': 'text-align:right' }, fmtRate(r.tx)),\n"
        "\t\t\t\tE('span', { 'class': 'airoha-npu-muted' }, _('RX/s')), E('span', { 'class': 'airoha-npu-text', 'style': 'text-align:right' }, fmtRate(r.rx))",
        "GDM rate display"
    )
    js = js[:gdm_start] + gdm + js[gdm_end:]

    cdm_start = js.find("\tfunction cdmCard(")
    cdm_end = js.find("\n\t// CDM4 / WDMA ring.", cdm_start)
    if cdm_start < 0 or cdm_end < 0:
        die("upstream CDM card function not found")
    cdm = js[cdm_start:cdm_end]
    cdm = once(cdm, "\t\tvar d = fe[key] || {};\n",
               "\t\tvar d = fe[key] || {};\n\t\tvar r = rates && rates[key] || {};\n",
               "CDM rate source")
    cdm = once(
        cdm,
        "\t\t\t])\n\t\t]);\n\t}",
        "\t\t\t]),\n"
        "\t\t\tE('div', { 'style': 'display:flex;justify-content:space-between;gap:6px;font-size:11px;margin-top:5px' }, [\n"
        "\t\t\t\tE('span', { 'class': 'airoha-npu-muted' }, _('CPU/s: %s').format(fmtRate(r.rx_cpu))),\n"
        "\t\t\t\tE('span', { 'class': 'airoha-npu-muted' }, _('HWF/s: %s').format(fmtRate(r.rx_hwf)))\n"
        "\t\t\t])\n"
        "\t\t]);\n\t}",
        "CDM rate display"
    )
    js = js[:cdm_start] + cdm + js[cdm_end:]

    ppe_start = js.find("\t// PPE engines with flow count")
    ppe_end = js.find("\n\t// PSE buffer", ppe_start)
    if ppe_start < 0 or ppe_end < 0:
        die("upstream PPE card block not found")
    ppe = js[ppe_start:ppe_end]
    ppe = once(ppe, "\tvar ppeCard =",
               "\tvar ppeRate = rates && rates.ppe || {};\n\tvar ppeCard =",
               "PPE occupancy rate source")
    ppe = once(
        ppe,
        "\n\t\t])\n\t]);",
        "\n\t\t]),\n"
        "\t\tE('div', { 'class': 'airoha-npu-muted', 'style': 'font-size:11px;margin-top:6px' }, _('Bound Δ/s: %s | Total Δ/s: %s').format(fmtSignedRate(ppeRate.bound), fmtSignedRate(ppeRate.total)))\n"
        "\t]);",
        "PPE occupancy delta display"
    )
    js = js[:ppe_start] + ppe + js[ppe_end:]

    # Keep a previous sample for the 5-second poll. The first rendered view
    # intentionally has no rate until a second sample has been collected.
    js = once(
        js,
        "\t\tvar memR = Array.isArray(st.memory_regions) ? st.memory_regions : [];\n",
        "\t\tvar memR = Array.isArray(st.memory_regions) ? st.memory_regions : [];\n"
        "\t\tvar lastCounterSample = { fe: fe, st: st, time: Date.now() };\n",
        "initial counter sample"
    )
    poll_start = js.find("\t\tpoll.add(L.bind(function()")
    poll_end = js.find("\n\t\t},this), 5);", poll_start)
    if poll_start < 0 or poll_end < 0:
        die("upstream poll block not found")
    poll = js[poll_start:poll_end]
    poll = once(
        poll,
        "\t\t\t\tvar entries = Array.isArray(ppe.entries)?ppe.entries:[];\n",
        "\t\t\t\tvar entries = Array.isArray(ppe.entries)?ppe.entries:[];\n"
        "\t\t\t\tvar now = Date.now();\n"
        "\t\t\t\tvar rates = lastCounterSample ? buildFeRates(fe, lastCounterSample.fe, st, lastCounterSample.st, now - lastCounterSample.time) : null;\n"
        "\t\t\t\tlastCounterSample = { fe: fe, st: st, time: now };\n",
        "poll counter sample"
    )
    poll = once(poll, "renderFeDiagram(fe, st)", "renderFeDiagram(fe, st, rates)", "poll rate-aware Frame Engine render")
    js = js[:poll_start] + poll + js[poll_end:]

    if mode == "experimental":
        backend = once(
            backend,
            "set_overclock() {" + chr(10),
            "set_overclock() {" + chr(10) + "\t[ -f /etc/airoha-npu-overclock.enabled ] || { echo '{" + chr(34) + "error" + chr(34) + ":" + chr(34) + "overclock is disabled; create /etc/airoha-npu-overclock.enabled to opt in" + chr(34) + "}'; return; }" + chr(10),
            "experimental opt-in gate"
        )
    # Keep both the dashboard heading and System Status menu title as
    # gettext keys, and emit the catalog under LUCI_BASENAME (airoha-npu).
    menu = json.loads(menu_path.read_text(encoding="utf-8"))
    menu_entry = menu.get("admin/status/npu")
    if not isinstance(menu_entry, dict) or menu_entry.get("title") != "SoC Status":
        die("unexpected SoC Status menu entry")
    menu_path.write_text(json.dumps(menu, ensure_ascii=False, indent="\\t") + "\\n", encoding="utf-8")

    po_text = po_source_path.read_text(encoding="utf-8")
    if '"Language: zh_Hans\\\\n"' not in po_text:
        die("Airoha NPU PO header must declare zh_Hans")
    po_text, po_count = re.subn(
        r'(?m)^msgid "Airoha SoC Status"\\nmsgstr ".*"
    js_path.write_text(js, encoding="utf-8")
    print("[OK] applied XG-040G-MD 500-1450 MHz experimental PLL and telemetry policy to " + str(package))

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=("stable", "experimental"), default="experimental")
    parser.add_argument("--package", type=Path, required=True)
    args = parser.parse_args()
    patch(args.package.resolve(), args.mode)

if __name__ == "__main__":
    main()
,
        'msgid "Airoha SoC Status"\\nmsgstr "主控芯片状态"',
        po_text,
        count=1
    )
    if po_count != 1:
        die("could not update Airoha SoC Status translation")
    if 'msgid "SoC Status"' not in po_text:
        po_text = po_text.rstrip() + '\\n\\nmsgid "SoC Status"\\nmsgstr "主控芯片状态"\\n'
    po_source_path.replace(po_target_path)
    po_target_path.write_text(po_text, encoding="utf-8")

    backend_path.write_text(backend, encoding="utf-8")
    js_path.write_text(js, encoding="utf-8")
    print("[OK] applied XG-040G-MD 500-1450 MHz experimental PLL and telemetry policy to " + str(package))

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=("stable", "experimental"), default="experimental")
    parser.add_argument("--package", type=Path, required=True)
    args = parser.parse_args()
    patch(args.package.resolve(), args.mode)

if __name__ == "__main__":
    main()
