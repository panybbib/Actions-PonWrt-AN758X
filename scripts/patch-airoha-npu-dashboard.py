#!/usr/bin/env python3
"""Apply XG-040G-MD policy and telemetry additions to pinned upstream luci-app-airoha-npu v1.3.1."""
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
    init_path = package / "root/etc/init.d/airoha-npu"
    defaults_path = package / "root/etc/uci-defaults/90-airoha-npu"
    for path in (backend_path, acl_path, js_path, makefile_path, menu_path, po_source_path, init_path, defaults_path):
        if not path.is_file():
            die("missing upstream v1.3.1 file: " + str(path))

    if po_target_path.exists():
        die("airoha-npu.po already exists; review duplicate translation catalogs")

    backend = backend_path.read_text(encoding="utf-8")
    # The upstream v1.3.1 backend reads 0x1fb50580/0x1fb51580 as CDM
    # counters. Those addresses are inside the GDM1/GDM2 windows on this
    # AN7581DT build, so never publish them as CPU/HWF packet counters.
    old_cdm_reads = """\t# CDM counters (TX_OK, RXCPU_OK, RXHWF_OK, RXCPU_DROP, RXHWF_DROP)
\tlocal cdm1_tx=$(devmem_dec 0x1fb50580)
\tlocal cdm1_rxcpu=$(devmem_dec 0x1fb50590)
\tlocal cdm1_rxhwf=$(devmem_dec 0x1fb50594)
\tlocal cdm1_rxcpud=$(devmem_dec 0x1fb505a0)
\tlocal cdm1_rxhwfd=$(devmem_dec 0x1fb505a4)

\tlocal cdm2_tx=$(devmem_dec 0x1fb51580)
\tlocal cdm2_rxcpu=$(devmem_dec 0x1fb51590)
\tlocal cdm2_rxhwf=$(devmem_dec 0x1fb51594)
\tlocal cdm2_rxcpud=$(devmem_dec 0x1fb515a0)
\tlocal cdm2_rxhwfd=$(devmem_dec 0x1fb515a4)"""
    backend = once(
        backend,
        old_cdm_reads,
        """\t# CDM P0/P5 counters are withheld until AN7581DT register offsets
\t# and field semantics are verified against authoritative documentation.""",
        "disable unverified CDM register reads"
    )
    old_cdm_json = """\tprintf '"cdm1":{"tx":%d,"rx_cpu":%d,"rx_hwf":%d,"rx_cpu_drop":%d,"rx_hwf_drop":%d},' "$cdm1_tx" "$cdm1_rxcpu" "$cdm1_rxhwf" "$cdm1_rxcpud" "$cdm1_rxhwfd"
\tprintf '"cdm2":{"tx":%d,"rx_cpu":%d,"rx_hwf":%d,"rx_cpu_drop":%d,"rx_hwf_drop":%d}}' "$cdm2_tx" "$cdm2_rxcpu" "$cdm2_rxhwf" "$cdm2_rxcpud" "$cdm2_rxhwfd" """
    backend = once(
        backend,
        old_cdm_json.rstrip(),
        """\tprintf '"cdm1":{"available":false},"cdm2":{"available":false}}'""",
        "mark CDM counters unavailable in RPC JSON"
    )
    acl_text = acl_path.read_text(encoding="utf-8")
    js = js_path.read_text(encoding="utf-8")
    # Match the XG-040G-MD DTS: GDM1 is the MT7530 CPU uplink, GDM2 is PON,
    # and GDM4 is the independent EN8811H 2.5G LAN1 interface.
    js = once(js, "gdmCard('gdm1', 'GDM1', _('Internal Switch (1G LAN3/4)'), 'P1')",
              "gdmCard('gdm1', 'GDM1', _('MT7530 Switch Uplink (LAN2/3/4)'), 'P1')",
              "GDM1 hardware topology label")
    js = once(js, "gdmCard('gdm2', 'GDM2', _('WAN (USXGMII 10G)'), 'P2')",
              "gdmCard('gdm2', 'GDM2', _('PON WAN (GEM Data Path)'), 'P2')",
              "GDM2 PON hardware label")
    js = once(js, "gdmCard('gdm4', 'GDM4', _('LAN2 (USXGMII 10G)'), 'P9')",
              "gdmCard('gdm4', 'GDM4', _('LAN1 (EN8811H 2.5G)'), 'P9')",
              "GDM4 LAN1 hardware label")
    makefile = makefile_path.read_text(encoding="utf-8")

    if "XG-040G-MD telemetry and PLL policy" in backend:
        die("dashboard policy patch already applied")
    if "PKG_VERSION:=1.3.1" not in makefile:
        die("expected luci-app-airoha-npu v1.3.1; update upstream lock and review the patcher")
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
    if "uci_persist_cpufreq() {" not in backend or "set_min_freq() {" not in backend:
        die("upstream v1.3.1 cpufreq persistence/min-frequency controls are missing")
    if "setMinFreq" not in acl_text or "+jsonfilter" not in makefile:
        die("upstream v1.3.1 RPC ACL or jsonfilter dependency is missing")
    init_text = init_path.read_text(encoding="utf-8")
    defaults_text = defaults_path.read_text(encoding="utf-8")
    if "config_load cpufreq" not in init_text or "START=96" not in init_text:
        die("upstream CPU settings boot-reapply service is missing or unexpected")
    if "/etc/init.d/airoha-npu enable" not in defaults_text:
        die("upstream CPU settings UCI defaults hook is missing")

    # Pin the product's direct ARM CPU PLL policy. Do not permit an rpcd
    # environment override to raise the ceiling above this mode-specific limit.
    backend = sub_once(
        backend,
        r'(?m)^:.*AIROHA_OC_MAX_MHZ.*1600.*$',
        "# XG-040G-MD policy ceiling; deliberately not environment-overridable.\nAIROHA_OC_MAX_MHZ=" + ("1500" if mode == "experimental" else "1400"),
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
    if backend.count("npu_cores") != 6:
        die("unexpected upstream v1.3.1 NPU watchdog-interrupt metric layout")
    backend = backend.replace("npu_cores", "npu_wdt_irq_lines")
    backend = backend.replace(
        "# Airoha SoC Status RPC backend for LuCI (NPU + CPU + Overclock)",
        "# Airoha SoC Status RPC backend for LuCI (XG-040G-MD telemetry and PLL policy)",
        1
    )

    backend = once(
        backend,
        '\tlocal npu_clock=0\n',
        '\t# Read the driver-cached identity/core count from 941-01 sysfs attributes.\n'
        '\tlocal npu_driver_fw_version="${npu_ver:-Unknown}"\n'
        '\tlocal npu_hw_cores=0\n'
        '\tif [ -n "$npu_device" ]; then\n'
        '\t\tlocal npu_sysfs="$npu_driver_path/$npu_device"\n'
        '\t\tif [ -r "$npu_sysfs/fw_version" ]; then\n'
        '\t\t\tnpu_driver_fw_version=$(cat "$npu_sysfs/fw_version" 2>/dev/null || echo "${npu_ver:-Unknown}")\n'
        '\t\t\t[ -n "$npu_driver_fw_version" ] || npu_driver_fw_version="${npu_ver:-Unknown}"\n'
        '\t\tfi\n'
        '\t\tif [ -r "$npu_sysfs/num_cores" ]; then\n'
        '\t\t\tnpu_hw_cores=$(as_uint "$(cat "$npu_sysfs/num_cores" 2>/dev/null || echo 0)")\n'
        '\t\tfi\n'
        '\tfi\n'
        '\tlocal npu_clock=0\n',
        "NPU sysfs identity and core-count reader"
    )
    backend = once(
        backend,
        """printf '{"npu_version":"%s","npu_loaded":%s,"npu_device":"%s","npu_clock":%d,"npu_wdt_irq_lines":%d,"offload_bound":%d""",
        """printf '{"npu_version":"%s","npu_driver_fw_version":"%s","npu_hw_cores":%d,"npu_loaded":%s,"npu_device":"%s","npu_clock":%d,"npu_wdt_irq_lines":%d,"offload_bound":%d""",
        "NPU sysfs identity JSON fields"
    )
    backend = once(
        backend,
        """\t\t"$(json_escape "${npu_ver:-Unknown}")" "$npu_loaded" "$(json_escape "${npu_device:-}")" "$(as_uint "${npu_clock:-0}")" "$npu_wdt_irq_lines" "$offload_bound" """,
        """\t\t"$(json_escape "${npu_ver:-Unknown}")" "$(json_escape "${npu_driver_fw_version:-Unknown}")" "$npu_hw_cores" "$npu_loaded" "$(json_escape "${npu_device:-}")" "$(as_uint "${npu_clock:-0}")" "$npu_wdt_irq_lines" "$offload_bound" """,
        "NPU sysfs identity JSON arguments"
    )

    backend = once(
        backend,
        '\tlocal npu_wdt_irq_lines offload_bound offload_total\n',
        '\t# Read the HQoS manager status without changing queue configuration.\n'
        '\tlocal hqos_status="{}"\n'
        '\tif command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then\n'
        '\t\tlocal hqos_raw\n'
        '\t\thqos_raw=$(ubus call hqos status "{}" 2>/dev/null)\n'
        '\t\tif [ -n "$hqos_raw" ] && printf "%s\\n" "$hqos_raw" | jsonfilter -e "@.airoha_tc.backend" >/dev/null 2>&1; then\n'
        '\t\t\thqos_status=$(printf "%s" "$hqos_raw" | tr -d "\\n")\n'
        '\t\tfi\n'
        '\tfi\n'
        '\tlocal npu_wdt_irq_lines offload_bound offload_total\n',
        "HQoS runtime status reader"
    )
    backend = sub_once(
        backend,
        r'("cpu_temp":%d)\}',
        r'\1,"hqos_status":%s}',
        "HQoS status JSON field"
    )
    backend = once(
        backend,
        '"$(as_uint "${cpu_temp:-0}")"\n}\n\nget_ppe_entries()',
        '"$(as_uint "${cpu_temp:-0}")" "$hqos_status"\n}\n\nget_ppe_entries()',
        "HQoS status JSON argument"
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

    backend = once(
        backend,
        '\tif [ "${actual:-0}" -eq 0 ]; then\n'
        '\t\tpll_restore\n'
        '\t\trestore_governor "$prev_gov"\n'
        '\t\techo \'{"error":"could not read back the new frequency; registers and governor restored"}\'\n'
        '\t\treturn\n'
        '\tfi\n',
        '\tif [ "${actual:-0}" -eq 0 ]; then\n'
        '\t\tpll_restore\n'
        '\t\trestore_governor "$prev_gov"\n'
        '\t\techo \'{"error":"could not read back the new frequency; registers and governor restored"}\'\n'
        '\t\treturn\n'
        '\tfi\n'
        '\tif [ "$actual" -ne "$target_mhz" ]; then\n'
        '\t\tpll_restore\n'
        '\t\trestore_governor "$prev_gov"\n'
        '\t\techo \'{"error":"PLL readback did not match requested frequency; registers and governor restored"}\'\n'
        '\t\treturn\n'
        '\tfi\n',
        "exact PLL frequency readback"
    )

    # Frontend uses the backend-reported bounds, but independently clamp the
    # displayed maximum to the mode-specific policy ceiling so future
    # upstream config/env changes cannot expose a larger UI range.
    js = once(js, "ocMax = parseInt(ocMax) || 1600;", "ocMax = Math.min(parseInt(ocMax) || " + ("1500" if mode == "experimental" else "1400") + ", " + ("1500" if mode == "experimental" else "1400") + ");", "frontend PLL maximum")
    js = once(js, "_('Firmware / Clock / Cores')", "_('Firmware / Clock / NPU Cores / WDT IRQ lines')", "frontend NPU metric label")
    js = once(js, "_('%s | %s | %d cores').format(st.npu_version||_('N/A'), st.npu_clock?(st.npu_clock/1e6).toFixed(0)+' MHz':_('N/A'), st.npu_cores||0)",
                 "_('%s | %s | %s cores | %d WDT IRQ lines').format((st.npu_driver_fw_version && st.npu_driver_fw_version !== 'Unknown') ? st.npu_driver_fw_version : (st.npu_version||_('N/A')), st.npu_clock?(st.npu_clock/1e6).toFixed(0)+' MHz':_('N/A'), st.npu_hw_cores > 0 ? String(st.npu_hw_cores) : _('N/A'), st.npu_wdt_irq_lines||0)",
                 "frontend NPU core and WDT IRQ metrics")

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

    qdma_helpers = r'''
function renderQdmaStatus(status) {
	status = status && typeof status === 'object' ? status : {};
	var hasCandidate = status.airoha_tc && typeof status.airoha_tc === 'object';
	var d = hasCandidate ? status.airoha_tc : {};
	var ets = d.ets && typeof d.ets === 'object' ? d.ets : {};
	var upload = d.upload_mac && typeof d.upload_mac === 'object' ? d.upload_mac : {};
	var download = d.download_mac && typeof d.download_mac === 'object' ? d.download_mac : {};
	var quanta = Array.isArray(ets.wrr_quanta) ? ets.wrr_quanta.join(' ') : '1514 1514 1514 1514';
	var priomap = Array.isArray(ets.priomap) ? ets.priomap.join(' ') : '4 5 6 7 3 2 1 0 4 5 6 7 3 2 1 0';
	var backend = status.backend || _('Not reported');
	if (backend === 'cpu') backend = 'CPU / IFB';
	else if (backend === 'airoha-tc') backend = _('Airoha Linux HTB / ETS candidate');
	var runtime = !hasCandidate ? _('Not reported') :
		status.hardware_active ? _('Hardware QoS active') :
		status.cpu_active ? _('CPU/IFB active') :
		status.running ? _('Running') : _('Stopped');
	var driver = !hasCandidate ? _('Not reported') :
		d.driver_ok ? (d.driver || 'airoha_eth') : _('Not detected');
	var htb = !hasCandidate || !d.installed ? _('Not tested') :
		d.htb_offload_verified === true ? _('Driver accepted') : _('Not verified');
	var etsStatus = !hasCandidate || !d.installed ? _('Not tested') :
		d.ets_offload_verified === true ? _('Driver accepted') : _('Not verified');
	var uploadStatus = !hasCandidate ? _('Not reported') :
		upload.supported === true ? _('Verified') : _('Not verified');
	var downloadStatus = !hasCandidate ? _('Not reported') :
		download.classification_verified === true ? _('Verified') : _('Not verified');
	var engines = Number(d.qdma_engines) || 2;
	var channels = Number(d.qdma_channels_per_engine) || 4;
	var queues = Number(d.qdma_queues_per_channel) || 8;
	var mem = d.qdma_memory && typeof d.qdma_memory === 'object' ? d.qdma_memory : {};
	var q0 = mem.qdma0 || {}, q1 = mem.qdma1 || {};
	var telemetry = d.qdma_telemetry && typeof d.qdma_telemetry === 'object' ? d.qdma_telemetry : {};
	var telemetryStatus = telemetry.runtime_initialization === 'ready' ? _('Initialized') : telemetry.runtime_initialization === 'failed' ? _('Initialization failed') : _('Not instrumented');
	var ringCounters = telemetry.per_ring_counters === 'available' ? _('Available') : _('Unavailable');
	var classifier = d.mac_classifier && typeof d.mac_classifier === 'object' ? d.mac_classifier : {};
	var classifierStatus = classifier.active === true ? _('Active') : _('Not implemented');
	var reserved = d.qdma_default_channel_reserved === true ? _('Yes') : _('Not reported');
	var maxClients = Number(d.max_clients) || 3;
	var bands = Number(ets.bands) || 8;
	var strictBands = Number(ets.strict_bands) || 4;
	var wrrBands = Number(ets.wrr_bands) || 4;
	function metric(label, value) {
		return E('div', { 'class': 'airoha-npu-card' }, [
			E('div', { 'class': 'airoha-npu-label' }, label),
			E('div', { 'class': 'airoha-npu-text', 'style': 'font-size:12px;font-weight:600;margin-top:3px' }, value)
		]);
	}
	return E('div', {}, [
		E('div', { 'class': 'airoha-npu-grid' }, [
			metric(_('Driver'), driver),
			metric(_('Selected HQoS backend'), backend),
			metric(_('QDMA engines'), String(engines)),
			metric(_('QoS channels / engine'), String(channels)),
			metric(_('Queues / channel'), String(queues)),
			metric(_('QDMA0 LAN SRAM'), '%s MiB / %s buffers'.format(Math.round(Number(q0.reserved_bytes || 0) / 1048576), Number(q0.expected_forward_buffers || 0))),
			metric(_('QDMA1 WAN SRAM'), '%s MiB / %s buffers'.format(Math.round(Number(q1.reserved_bytes || 0) / 1048576), Number(q1.expected_forward_buffers || 0))),
			metric(_('Buffer initialization'), telemetryStatus),
			metric(_('Per-ring drop counters'), ringCounters),
			metric(_('Unified MAC classifier'), classifierStatus),
			metric(_('Runtime status'), runtime),
			metric(_('HTB hardware offload'), htb),
			metric(_('ETS hardware offload'), etsStatus),
			metric(_('Upload MAC classification'), uploadStatus),
			metric(_('Download MAC classification'), downloadStatus)
		]),
		E('div', { 'class': 'airoha-npu-card', 'style': 'margin-top:8px' }, [
			E('div', { 'class': 'airoha-npu-title', 'style': 'font-size:12px;margin-bottom:5px' }, _('ETS candidate parameter template')),
			E('div', { 'class': 'airoha-npu-muted', 'style': 'font-size:11px;margin-bottom:3px' },
				_('Band layout: %d bands, %d strict, %d WRR').format(bands, strictBands, wrrBands)),
			E('div', { 'class': 'airoha-npu-muted', 'style': 'font-size:11px;margin-bottom:3px' },
				_('WRR quanta: %s').format(quanta)),
			E('div', { 'class': 'airoha-npu-muted', 'style': 'font-size:11px;margin-bottom:3px;word-break:break-word' },
				_('Priority map: %s').format(priomap)),
			E('div', { 'class': 'airoha-npu-muted', 'style': 'font-size:11px' },
				_('Per engine: %d channels x %d queues; default reserved: %s; candidate client limit: %d').format(channels, queues, reserved, maxClients))
		]),
		E('p', { 'class': 'airoha-npu-muted', 'style': 'font-size:11px;margin-top:6px' },
			_('Candidate settings only; active hardware queues are reported separately.'))
	]);
}

'''
    js = once(js, "\n/* ── CPU Frequency ── */", "\n" + qdma_helpers + "\n/* ── CPU Frequency ── */", "QDMA status renderer")
    js = once(
        js,
        "E('div',{'id':'airoha-npu-fe-container'}, renderFeDiagram(fe, st))\n\t\t\t]),\n\n\t\t\t// PPE Flow Table",
        "E('div',{'id':'airoha-npu-fe-container'}, renderFeDiagram(fe, st))\n\t\t\t]),\n\n\t\t\t// Read-only QDMA/HTB/ETS capability and runtime state.\n\t\t\tE('div',{'class':'cbi-section'},[\n\t\t\t\tE('h3',{},_('QDMA Hardware QoS')),\n\t\t\t\tE('div',{'id':'airoha-npu-qdma-status'}, renderQdmaStatus(st.hqos_status || {}))\n\t\t\t]),\n\n\t\t\t// PPE Flow Table",
        "QDMA status panel insertion"
    )

    js = once(js, "_('PPE init, WDMA rings, flow stats')", "_('PPE init, WDMA rings, optional flow stats')", "optional PPE flow stats label")

    # Distinguish historical PSE counters from drops observed during the latest poll.
    pse_helper = (
        "\tvar ports = Array.isArray(fe.pse_ports) ? fe.pse_ports : [];\n"
        "\tvar baseline = {};\n"
        "\ttry { baseline = JSON.parse(localStorage.getItem('airoha_pse_drop_baseline') || '{}'); } catch(e) {}\n"
        "\tvar lastPseDrops = window._lastPseDrops || {};\n"
        "\twindow._lastPseDrops = lastPseDrops;\n"
        "\tfunction dropState(port, value) {\n"
        "\t\tvar current = Number(value) || 0;\n"
        "\t\tvar base = Number(baseline[port]) || 0;\n"
        "\t\tif (current < base) {\n"
        "\t\t\tbase = 0;\n"
        "\t\t\tbaseline[port] = 0;\n"
        "\t\t\ttry { localStorage.setItem('airoha_pse_drop_baseline', JSON.stringify(baseline)); } catch(e) {}\n"
        "\t\t}\n"
        "\t\tvar previous = lastPseDrops[port];\n"
        "\t\tvar active = previous !== undefined && current > previous;\n"
        "\t\tlastPseDrops[port] = current;\n"
        "\t\treturn { count: Math.max(0, current - base), active: active };\n"
        "\t}\n"
    )
    js = once(js, "\tvar ports = Array.isArray(fe.pse_ports) ? fe.pse_ports : [];\n",
              pse_helper, "PSE drop-state helper")
    js = once(
        js,
        "var p7 = ports[7] || { iq: 0, oq: 0, drops: 0 };",
        "var p7 = ports[7] || { iq: 0, oq: 0, drops: 0 };\n\tvar p7Drop = dropState(7, p7.drops);",
        "P7 drop baseline"
    )
    js = once(
        js,
        "p7.drops > 0 ? E('span', { 'class': 'airoha-npu-error' }, _('Drop %s').format(fmtK(p7.drops))) : null",
        "p7Drop.count > 0 ? E('span', { 'class': p7Drop.active ? 'airoha-npu-error' : 'airoha-npu-muted', 'title': p7Drop.active ? _('Active packet drops detected') : _('Historical cumulative drops') }, _('Drop %s').format(fmtK(p7Drop.count))) : null",
        "P7 current/history drop rendering"
    )
    port_start = js.find("\tvar portCells = ports.filter(function(p){ return p.port !== 7 && p.port !== 3; }).map(function(p) {")
    port_end_marker = "\n\t});\n\n\treturn E('div', {}, ["
    port_end = js.find(port_end_marker, port_start)
    if port_start < 0 or port_end < 0:
        die("upstream PSE port-cell block not found")
    port_cells = (
        "\tvar portCells = ports.filter(function(p){ return p.port !== 7 && p.port !== 3; }).map(function(p) {\n"
        "\t\tvar name = psePortMap[p.port] || '';\n"
        "\t\tvar drop = dropState(p.port, p.drops);\n"
        "\t\tvar cellCls = drop.active ? ' airoha-npu-pse-cell-drop' : '';\n"
        "\t\tvar badge = null;\n"
        "\t\tif (drop.active)\n"
        "\t\t\tbadge = E('span', { 'class': 'airoha-npu-error', 'title': _('Active packet drops detected') }, fmtK(drop.count));\n"
        "\t\telse if (drop.count > 0)\n"
        "\t\t\tbadge = E('span', { 'class': 'airoha-npu-muted', 'title': _('Historical cumulative drops') }, fmtK(drop.count));\n"
        "\t\treturn E('div', { 'class': 'airoha-npu-pse-cell' + cellCls }, [\n"
        "\t\t\tE('div', { 'class': 'airoha-npu-text', 'style': 'font-weight:600;font-size:11px' }, ('P'+p.port+' '+name).trim()),\n"
        "\t\t\tE('div', { 'style': 'display:flex;gap:8px;font-size:11px;margin-top:2px' }, [\n"
        "\t\t\t\tE('span', { 'class': 'airoha-npu-muted' }, 'IQ '+p.iq),\n"
        "\t\t\t\tE('span', { 'class': 'airoha-npu-muted' }, 'OQ '+p.oq),\n"
        "\t\t\t\tbadge\n"
        "\t\t\t].filter(Boolean))\n"
        "\t\t]);\n"
        "\t});"
    )
    js = js[:port_start] + port_cells + js[port_end + len("\n\t});"):]
    old_pse_title = (
        "\t\tE('div', { 'class': 'airoha-npu-text', 'style': 'font-size:12px;font-weight:600;margin-bottom:6px' }, _('PSE Port Queue Status')),\n"
        "\t\tE('div', { 'class': 'airoha-npu-pse-grid' }, portCells)"
    )
    new_pse_title = (
        "\t\tE('div', { 'style': 'display:flex;justify-content:space-between;align-items:center;margin-bottom:6px' }, [\n"
        "\t\t\tE('span', { 'class': 'airoha-npu-text', 'style': 'font-size:12px;font-weight:600' }, _('PSE Port Queue Status')),\n"
        "\t\t\tE('button', {\n"
        "\t\t\t\t'class': 'cbi-button cbi-button-neutral',\n"
        "\t\t\t\t'style': 'padding:1px 6px;font-size:11px;line-height:1.4',\n"
        "\t\t\t\t'click': function(ev) {\n"
        "\t\t\t\t\tev.preventDefault();\n"
        "\t\t\t\t\tvar b = {};\n"
        "\t\t\t\t\tports.forEach(function(port){ b[port.port] = Number(port.drops) || 0; });\n"
        "\t\t\t\t\ttry { localStorage.setItem('airoha_pse_drop_baseline', JSON.stringify(b)); } catch(e) {}\n"
        "\t\t\t\t\tvar fc = document.getElementById('airoha-npu-fe-container');\n"
        "\t\t\t\t\tif (fc) { fc.innerHTML = ''; fc.appendChild(renderFeDiagram(fe, st, rates)); }\n"
        "\t\t\t\t}\n"
        "\t\t\t}, _('Reset Drop Baseline'))\n"
        "\t\t]),\n"
        "\t\tE('div', { 'class': 'airoha-npu-pse-grid' }, portCells)"
    )
    js = once(js, old_pse_title, new_pse_title, "PSE baseline reset button")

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
    cdm_card = (
        "\tfunction cdmCard(key, name, label, pse) {\n"
        "\t\treturn E('div', { 'class': 'airoha-npu-card' }, [\n"
        "\t\t\tE('div', { 'style': 'display:flex;justify-content:space-between;gap:8px;margin-bottom:4px' }, [\n"
        "\t\t\t\tE('span', { 'class': 'airoha-npu-title', 'style': 'font-size:13px' }, name+' '+pse),\n"
        "\t\t\t\tE('span', { 'class': 'airoha-npu-label' }, label)\n"
        "\t\t\t]),\n"
        "\t\t\tE('div', { 'class': 'airoha-npu-muted', 'style': 'font-size:11px' }, _('CDM counters unavailable: AN7581DT register offsets are not yet verified.'))\n"
        "\t\t]);\n"
        "\t}"
    )
    js = js[:cdm_start] + cdm_card + js[cdm_end:]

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

    # Keep a previous sample for the 10-second poll. The first rendered view
    # intentionally has no rate until a second sample has been collected.
    js = once(
        js,
        "\t\tvar memR = Array.isArray(st.memory_regions) ? st.memory_regions : [];\n",
        "\t\tvar memR = Array.isArray(st.memory_regions) ? st.memory_regions : [];\n"
        "\t\tvar lastCounterSample = { fe: fe, st: st, time: Date.now() };\n",
        "initial counter sample"
    )
    poll_start = js.find("\t\tpoll.add(L.bind(function()")
    poll_end = js.find("\n\t\t},this), 10);", poll_start)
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
    poll = once(poll,
        "var fc=document.getElementById('airoha-npu-fe-container'); if(fc){fc.innerHTML='';fc.appendChild(renderFeDiagram(fe, st, rates));}",
        "var fc=document.getElementById('airoha-npu-fe-container'); if(fc){fc.innerHTML='';fc.appendChild(renderFeDiagram(fe, st, rates));}\n\t\t\t\tvar qd=document.getElementById('airoha-npu-qdma-status'); if(qd){qd.innerHTML='';qd.appendChild(renderQdmaStatus(st.hqos_status || {}));}",
        "poll QDMA status refresh"
    )
    js = js[:poll_start] + poll + js[poll_end:]

    for token in ("ubus call hqos status", '"hqos_status":%s', 'local hqos_status="{}"'):
        if token not in backend:
            die("HQoS status RPC contract missing: " + token)
    if "0x1fb50580" in backend or "0x1fb51580" in backend:
        die("unverified CDM register reads remain in the RPC backend")
    if "HW Offload: %s%%" in js or "CPU/s: %s" in js or "HWF/s: %s" in js:
        die("unverified CDM offload ratio/rate UI remains")
    if '"cdm1":{"available":false},"cdm2":{"available":false}' not in backend:
        die("CDM unavailable status must be explicit until register semantics are verified")
    for token in ("function renderQdmaStatus(status)", "QDMA Hardware QoS", "renderQdmaStatus(st.hqos_status || {})", "airoha-npu-qdma-status"):
        if token not in js:
            die("QDMA status UI contract missing: " + token)
    if mode == "experimental":
        backend = once(
            backend,
            "set_overclock() {" + chr(10),
            """set_overclock() {\n\t[ -f /etc/airoha-npu-overclock.enabled ] || { echo '{"error":"overclock is disabled; create /etc/airoha-npu-overclock.enabled to opt in"}'; return; }\n""" + chr(10),
            "experimental overclock opt-in gate"
        )

    # Keep both the dashboard heading and System Status menu title as
    # gettext keys, and emit the catalog under LUCI_BASENAME (airoha-npu).
    menu = json.loads(menu_path.read_text(encoding="utf-8"))
    menu_entry = menu.get("admin/status/npu")
    if not isinstance(menu_entry, dict) or menu_entry.get("title") != "SoC Status":
        die("unexpected SoC Status menu entry")
    menu_path.write_text(json.dumps(menu, ensure_ascii=False, indent="\t") + "\n", encoding="utf-8")

    po_text = po_source_path.read_text(encoding="utf-8")
    if '"Language: zh_Hans\\n"' not in po_text:
        die("Airoha NPU PO header must declare zh_Hans")
    # Upstream v1.3.1 release 2 renamed the dashboard heading gettext
    # key from "Airoha SoC Status" to "SoC Status". Accept either catalog
    # shape and normalize the translated label without requiring both keys.
    if 'msgid "Airoha SoC Status"' in po_text:
        po_text, legacy_po_count = re.subn(
            r'(?m)^msgid "Airoha SoC Status"\nmsgstr ".*"$',
            'msgid "Airoha SoC Status"\nmsgstr "主控芯片状态"',
            po_text,
            count=1
        )
        if legacy_po_count != 1:
            die("could not update legacy Airoha SoC Status translation")
    if 'msgid "SoC Status"' in po_text:
        po_text, menu_po_count = re.subn(
            r'(?m)^msgid "SoC Status"\nmsgstr ".*"$',
            'msgid "SoC Status"\nmsgstr "主控芯片状态"',
            po_text,
            count=1
        )
        if menu_po_count != 1:
            die("could not update SoC Status menu translation")
    else:
        po_text = po_text.rstrip() + '\n\nmsgid "SoC Status"\nmsgstr "主控芯片状态"\n'
    for msgid, msgstr in {
        "Reset Drop Baseline": "重置丢包基准",
        "Active packet drops detected": "检测到新增丢包",
        "Historical cumulative drops": "历史累计丢包",
        "MT7530 Switch Uplink (LAN2/3/4)": "MT7530交换机上联（LAN2/3/4）",
        "PON WAN (GEM Data Path)": "PON广域网（GEM数据通路）",
        "LAN1 (EN8811H 2.5G)": "LAN1（EN8811H 2.5G）",
        "Firmware / Clock / NPU Cores (driver-reported) / WDT IRQ lines": "固件 / 时钟 / NPU 核心数（驱动报告）/ 看门狗中断线",
        "%s | %s | %s cores | %d WDT IRQ lines": "%s | %s | %s 个核心 | %d 条看门狗中断线",
        "QDMA Hardware QoS": "QDMA 硬件 QoS",
        "Airoha Linux HTB / ETS candidate": "Airoha Linux HTB / ETS 候选",
        "Driver": "驱动",
        "Selected HQoS backend": "当前 HQoS 后端",
        "QDMA engines": "QDMA 引擎数",
        "QoS channels / engine": "每引擎 QoS 通道数",
        "Queues / channel": "每通道队列数",
        "QDMA0 LAN SRAM": "QDMA0 LAN SRAM",
        "QDMA1 WAN SRAM": "QDMA1 WAN SRAM",
        "Buffer initialization": "缓冲池初始化状态",
        "Per-ring drop counters": "逐 Ring 丢包计数",
        "Unified MAC classifier": "统一 MAC 分类器",
        "Initialized": "已初始化",
        "Initialization failed": "初始化失败",
        "Not instrumented": "驱动尚未提供状态",
        "Available": "可用",
        "Unavailable": "不可用",
        "Not implemented": "尚未实现",
        "Per engine: %d channels x %d queues; default reserved: %s; candidate client limit: %d": "每引擎：%d 通道 x %d 队列；默认通道预留：%s；候选客户端上限：%d",
        "QDMA channels": "QDMA 通道",
        "Runtime status": "运行状态",
        "HTB hardware offload": "HTB 硬件卸载",
        "ETS hardware offload": "ETS 硬件卸载",
        "Upload MAC classification": "上传方向 MAC 分类",
        "Download MAC classification": "下载方向 MAC 分类",
        "ETS candidate parameter template": "ETS 候选参数模板",
        "Band layout: %d bands, %d strict, %d WRR": "队列结构：%d 个 band、%d 个严格优先级、%d 个 WRR",
        "WRR quanta: %s": "WRR quanta：%s",
        "Priority map: %s": "优先级映射：%s",
        "QDMA capacity: %d channels; default reserved: %s; per-MAC limit: %d": "QDMA 容量：%d 通道；默认队列预留：%s；每 MAC 上限：%d",
        "Yes": "是",
        "Not reported": "未提供",
        "Not detected": "未识别",
        "Hardware QoS active": "硬件 QoS 运行中",
        "CPU/IFB active": "CPU/IFB 软件整形运行中",
        "Running": "运行中",
        "Stopped": "未运行",
        "Verified": "已验证",
        "Driver accepted": "驱动已接受",
        "PPE init, WDMA rings, optional flow stats": "PPE 初始化、WDMA 环、可选流统计",
        "Not verified": "未验证",
        "CDM counters unavailable: AN7581DT register offsets are not yet verified.": "CDM 计数器暂不可用：尚未核实 AN7581DT 寄存器偏移。",
        "Not tested": "未测试",
        "Candidate settings only; active hardware queues are reported separately": "仅为候选参数；硬件队列是否启用以运行时状态为准",
    }.items():
        if 'msgid "' + msgid + '"' not in po_text:
            po_text = po_text.rstrip() + '\n\nmsgid "' + msgid + '"\nmsgstr "' + msgstr + '"\n'

    po_source_path.replace(po_target_path)
    po_target_path.write_text(po_text, encoding="utf-8")

    acl_path.write_text(json.dumps(acl, ensure_ascii=False, indent="\t") + "\n", encoding="utf-8")
    backend_path.write_text(backend, encoding="utf-8")
    js_path.write_text(js, encoding="utf-8")
    print("[OK] applied XG-040G-MD PLL, telemetry and zh_Hans translation policy to " + str(package))

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=("stable", "experimental"), default="stable")
    parser.add_argument("--package", type=Path, required=True)
    args = parser.parse_args()
    patch(args.package.resolve(), args.mode)

if __name__ == "__main__":
    main()
