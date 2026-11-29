#!/usr/bin/env python3
"""Patch the pinned luanmuc AN7581 dashboard for stable/experimental builds."""
from pathlib import Path
import argparse
import json
import re
import sys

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
    for path in (backend_path, acl_path, js_path):
        if not path.is_file():
            die("missing package file: " + str(path))

    backend = backend_path.read_text(encoding="utf-8")
    acl_text = acl_path.read_text(encoding="utf-8")
    js = js_path.read_text(encoding="utf-8")
    if "AN7581 dashboard hardening" in backend:
        die("dashboard patch already applied")

    # IRQ rows are not a count of active NPU cores. Report them accurately.
    if backend.count("npu_cores") != 3:
        die("unexpected NPU IRQ metric layout")
    backend = backend.replace("npu_cores", "npu_wdt_irq_lines")
    backend = backend.replace(
        "# Airoha SoC Status RPC backend for LuCI (NPU + CPU + Overclock)",
        "# Airoha SoC Status RPC backend for LuCI (AN7581 dashboard hardening)", 1
    )

    acl = json.loads(acl_text)
    app_acl = acl.get("luci-app-airoha-npu")
    if not isinstance(app_acl, dict):
        die("unexpected ACL structure")
    write_file_acl = app_acl.get("write", {}).get("file", {})
    if "/dev/mem" not in write_file_acl:
        die("expected /dev/mem ACL entry is missing")
    del write_file_acl["/dev/mem"]

    if mode == "stable":
        methods = app_acl.get("write", {}).get("ubus", {}).get("luci.airoha_npu", [])
        if "setOverclock" not in methods:
            die("stable ACL expected setOverclock method")
        methods.remove("setOverclock")
        app_acl["description"] = "Grant access to Airoha SoC monitoring and cpufreq controls"

        # Stable firmware must use only the kernel-managed cpufreq/OPP interface.
        backend = sub_once(
            backend,
            r"\n\t# Read actual PLL frequency from hardware.*?(?=\n\t# === CPU Temperature ===)",
            "\n\tlocal pll_freq_mhz=0\n\t# CPU frequency telemetry is read from the kernel cpufreq interface.\n",
            "stable PLL read removal",
            re.S
        )
        backend = sub_once(
            backend,
            r"\nset_overclock\(\) \{.*?(?=\nget_frame_engine\(\) \{)",
            "\n",
            "stable PLL write function removal",
            re.S
        )
        backend = sub_once(
            backend,
            r',\"setOverclock\":\{\"freq_mhz\":\"int\"\}',
            "",
            "stable RPC method removal"
        )
        backend = sub_once(
            backend,
            r'\n\t\t\tsetOverclock\)\n\t\t\t\tread input\n\t\t\t\tset_overclock "\$input"\n\t\t\t\t;;',
            "",
            "stable RPC dispatcher removal"
        )
        js = sub_once(
            js,
            r"^var callSetOverclock = .*?;\n",
            "",
            "stable frontend overclock RPC removal",
            re.M
        )
        js = sub_once(
            js,
            r"\nfunction renderOcControls\(\) \{.*?(?=\n/\* ── PPE Table ── \*/)",
            "\n",
            "stable frontend overclock controls removal",
            re.S
        )
        js = sub_once(
            js,
            r"^\s*E\('tr',\{'class':'tr'\},\[ E\('td',\{'class':'td'\},E\('strong',\{\},_\('Overclock'\)\)\), E\('td',\{'class':'td'\}, renderOcControls\(\)\) \]\),\n",
            "",
            "stable frontend overclock row removal",
            re.M
        )
    else:
        # Experimental-only PLL programming: off by default, requires a deliberate
        # root-side marker file. This does not add voltage/AVS control.
        backend = once(
            backend,
            "set_overclock() {\n",
            "set_overclock() {\n"
            "\t[ -f /etc/airoha-npu-overclock.enabled ] || { echo '{\"error\":\"overclock is disabled; create /etc/airoha-npu-overclock.enabled to opt in\"}'; return; }\n",
            "experimental opt-in gate"
        )
        backend = once(
            backend,
            '\ttarget_mhz=$(echo "$1" | jsonfilter -e "@.freq_mhz" 2>/dev/null)\n\tif [ -z "$target_mhz" ]; then',
            '\ttarget_mhz=$(echo "$1" | jsonfilter -e "@.freq_mhz" 2>/dev/null)\n'
            '\tcase "$target_mhz" in ""|*[!0-9]*) echo \'{"error":"freq_mhz must be an integer"}\'; return ;; esac\n'
            '\tif [ -z "$target_mhz" ]; then',
            "experimental integer validation"
        )
        backend = once(
            backend,
            "# Validate range (500-1600, crash likely above 1500 at stock voltage)",
            "# Experimental ceiling: 1450 MHz. This does not imply voltage or thermal safety.",
            "experimental ceiling comment"
        )
        backend = once(backend, '"frequency must be 500-1600 MHz"', '"experimental frequency must be 500-1450 MHz"', "experimental error range")
        backend = once(backend, '[ "$target_mhz" -gt 1600 ]', '[ "$target_mhz" -gt 1450 ]', "experimental hard ceiling")
        app_acl["description"] = "Grant access to Airoha SoC monitoring and gated experimental overclock controls"

    # Serialize ACL deterministically; no web session receives raw /dev/mem access.
    acl_path.write_text(json.dumps(acl, ensure_ascii=False, indent="\t") + "\n", encoding="utf-8")

    # Accurate IRQ terminology on both branch variants.
    js = once(js, "_('Firmware / Clock / Cores')", "_('Firmware / Clock / WDT IRQ lines')", "frontend IRQ label")
    js = once(js, "(st.npu_cores||0)+' cores'", "(st.npu_wdt_irq_lines||0)+' IRQ lines'", "frontend IRQ value")

    if mode == "experimental":
        js = once(js, "'max':'1600'", "'max':'1450'", "experimental UI maximum")
        js = once(js, "f<500||f>1600", "f<500||f>1450", "experimental UI validation")
        js = once(js, "'value':'1400'", "'value':'1200'", "experimental UI safe default")
        js = once(js, "if(f>1400&&!confirm(_('Frequencies above 1400 MHz may be unstable. Continue?'))) return;",
                  "if(f>1200&&!confirm(_('Frequencies above 1200 MHz exceed the stock AN7581 OPP ceiling. Continue with this experiment?'))) return;",
                  "experimental UI confirmation threshold")
        js = once(js, "_('Frequency must be 500-1600 MHz')", "_('Experimental frequency must be 500-1450 MHz')", "experimental UI range warning")
        js = once(
            js,
            "_('Direct PLL programming. Governor locked to performance. Stock max: 1200 MHz. Tested stable up to 1500 MHz.')",
            "_('EXPERIMENTAL: direct PLL writes; no voltage/AVS control. Disabled by default. Enable only with /etc/airoha-npu-overclock.enabled. Instability may hang the router.')",
            "experimental UI safety warning"
        )
    else:
        # A stable build must not contain a hidden PLL register fallback.
        if "callSetOverclock" in js or "renderOcControls" in js or "setOverclock" in backend:
            die("stable output still exposes an overclock path")

    # Counter-rate reporting. GDM/CDM registers are 32-bit cumulative counters.
    # A high-to-low transition is accepted as wrap only near the 32-bit boundary;
    # other decreases are treated as driver reset and the rate is suppressed.
    rate_helpers = r'''
function counterRate(current, previous, elapsedMs) {
	if (elapsedMs <= 0) return null;
	var c = Number(current), p = Number(previous);
	if (!isFinite(c) || !isFinite(p)) return null;
	var delta;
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
    js = once(js, "\nfunction calcTotalMem(regions) {", "\n" + rate_helpers + "\nfunction calcTotalMem(regions) {", "counter-rate helper insertion")
    js = once(js, "function renderFeDiagram(fe, st) {", "function renderFeDiagram(fe, st, rates) {", "Frame Engine rate argument")

    gdm_start = js.find("function gdmCard(")
    gdm_end = js.find("\n\t// Helper: CDM offload bar", gdm_start)
    if gdm_start < 0 or gdm_end < 0:
        die("GDM card block not found")
    gdm = js[gdm_start:gdm_end]
    gdm = once(gdm, "\t\tvar active = d.tx > 0 || d.rx > 0;\n", "\t\tvar active = d.tx > 0 || d.rx > 0;\n\t\tvar r = rates && rates[key] || {};\n", "GDM rate values")
    gdm = once(
        gdm,
        "E('span', { 'class': 'soc-muted' }, 'RX'), E('span', { 'class': 'soc-text', 'style': 'text-align:right' }, fmtK(d.rx))",
        "E('span', { 'class': 'soc-muted' }, 'RX'), E('span', { 'class': 'soc-text', 'style': 'text-align:right' }, fmtK(d.rx)),\n"
        "\t\t\t\tE('span', { 'class': 'soc-muted' }, 'TX/s'), E('span', { 'class': 'soc-text', 'style': 'text-align:right' }, fmtRate(r.tx)),\n"
        "\t\t\t\tE('span', { 'class': 'soc-muted' }, 'RX/s'), E('span', { 'class': 'soc-text', 'style': 'text-align:right' }, fmtRate(r.rx))",
        "GDM rate display"
    )
    js = js[:gdm_start] + gdm + js[gdm_end:]

    cdm_start = js.find("function cdmCard(")
    cdm_end = js.find("\n\t// NPU indicator", cdm_start)
    if cdm_start < 0 or cdm_end < 0:
        die("CDM card block not found")
    cdm = js[cdm_start:cdm_end]
    cdm = once(cdm, "\t\tvar d = fe[key] || {};\n", "\t\tvar d = fe[key] || {};\n\t\tvar r = rates && rates[key] || {};\n", "CDM rate values")
    cdm = once(
        cdm,
        "\t\t\t])\n\t\t]);\n\t}",
        "\t\t\t]),\n"
        "\t\t\tE('div', { 'style': 'display:flex;justify-content:space-between;font-size:11px;margin-top:5px' }, [\n"
        "\t\t\t\tE('span', { 'class': 'soc-muted' }, _('CPU/s: ') + fmtRate(r.rx_cpu)),\n"
        "\t\t\t\tE('span', { 'class': 'soc-muted' }, _('HWF/s: ') + fmtRate(r.rx_hwf))\n"
        "\t\t\t])\n"
        "\t\t]);\n\t}",
        "CDM rate display"
    )
    js = js[:cdm_start] + cdm + js[cdm_end:]

    ppe_start = js.find("\t// PPE engines with flow count")
    ppe_end = js.find("\n\t// PSE buffer", ppe_start)
    if ppe_start < 0 or ppe_end < 0:
        die("PPE card block not found")
    ppe = js[ppe_start:ppe_end]
    ppe = once(ppe, "\tvar ppeCard =", "\tvar ppeRate = rates && rates.ppe || {};\n\tvar ppeCard =", "PPE gauge rate values")
    ppe = once(
        ppe,
        "\t\t])\n\t]);",
        "\t\t]),\n"
        "\t\tE('div', { 'class': 'soc-muted', 'style': 'font-size:11px;margin-top:6px' }, _('Bound Δ/s: ') + fmtSignedRate(ppeRate.bound) + ' | ' + _('Total Δ/s: ') + fmtSignedRate(ppeRate.total))\n"
        "\t]);",
        "PPE occupancy rate display"
    )
    js = js[:ppe_start] + ppe + js[ppe_end:]

    # Optional debugfs sources must fail independently, not blank the entire view.
    loader = '''
function loadStatusData() {
	return Promise.all([
		L.resolveDefault(callNpuStatus(), {}),
		L.resolveDefault(callPpeEntries(), {}),
		L.resolveDefault(callFrameEngine(), {})
	]);
}

'''
    js = once(js, "/* ── Main View ── */", loader + "/* ── Main View ── */", "resilient data loader")
    js = once(js, "\t\treturn Promise.all([ callNpuStatus(), callPpeEntries(), callFrameEngine() ]);", "\t\treturn loadStatusData();", "initial resilient load")
    js = once(
        js,
        "\t\tvar tempDisplay = cpuTemp > 0 ? (cpuTemp + ' °C') : 'N/A';\n",
        "\t\tvar tempDisplay = cpuTemp > 0 ? (cpuTemp + ' °C') : 'N/A';\n\t\tvar lastCounterSample = { fe: fe, st: st, time: Date.now() };\n",
        "initial sample state"
    )
    if js.count("renderFeDiagram(fe, st)") != 2:
        die("initial/poll Frame Engine render call layout changed")
    js = js.replace("renderFeDiagram(fe, st)", "renderFeDiagram(fe, st, null)", 1)
    js = once(
        js,
        "\t\t\treturn Promise.all([ callNpuStatus(), callPpeEntries(), callFrameEngine() ]).then(L.bind(function(d) {",
        "\t\t\treturn loadStatusData().then(L.bind(function(d) {",
        "poll resilient load"
    )
    js = once(
        js,
        "\t\t\t\tvar freqSrc = st.cpu_freq_source || 'cpufreq';\n",
        "\t\t\t\tvar now = Date.now();\n"
        "\t\t\t\tvar rates = lastCounterSample ? buildFeRates(fe, lastCounterSample.fe, st, lastCounterSample.st, now - lastCounterSample.time) : null;\n"
        "\t\t\t\tlastCounterSample = { fe: fe, st: st, time: now };\n",
        "poll counter sample"
    )
    js = once(js, "renderFeDiagram(fe, st)", "renderFeDiagram(fe, st, rates)", "poll Frame Engine render")

    js_path.write_text(js, encoding="utf-8")
    if mode == "experimental":
        backend = once(
            backend,
            "set_overclock() {\\n",
            "set_overclock() {\\n\\t[ -f /etc/airoha-npu-overclock.enabled ] || { echo '{\\\"error\\\":\\\"overclock is disabled; create /etc/airoha-npu-overclock.enabled to opt in\\\"}'; return; }\\n",
            "experimental opt-in gate"
        )
    backend_path.write_text(backend, encoding="utf-8")
    print("[OK] applied " + mode + " dashboard hardening to " + str(package))

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=("stable", "experimental"), required=True)
    parser.add_argument("--package", type=Path, required=True)
    args = parser.parse_args()
    patch(args.package.resolve(), args.mode)

if __name__ == "__main__":
    main()
