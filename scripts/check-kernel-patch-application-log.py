#!/usr/bin/env python3
"""Verify complete AN7581 patch application without rejects or fuzz.

GNU patch --verbose reports successful hunks only when they need an offset;
exact-context hunks are intentionally silent. Hunk coverage is validated
against the staged unified-diff files, and selected AN7581 RX/QDMA patches
must apply without offsets, fuzz, rejects, or missing target files.
"""
from pathlib import Path
import re
import sys

EXPECTED_FILES = {
    "922-net-airoha-add-AN7581-PON-data-and-control-paths.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
        "drivers/net/ethernet/airoha/airoha_eth.h",
        "drivers/net/ethernet/airoha/airoha_regs.h",
        "include/linux/airoha-eth.h",
    },
    "923-net-airoha-complete-AN7581-PON-GDM-control-and-TX-path.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
    },
    "925-net-airoha-add-PON-PPE-offload-metadata.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
        "drivers/net/ethernet/airoha/airoha_eth.h",
        "drivers/net/ethernet/airoha/airoha_ppe.c",
    },
    "928-net-airoha-expose-PPE-bind-rate-threshold.patch": {
        "drivers/net/ethernet/airoha/airoha_ppe_debugfs.c",
    },
    "932-net-airoha-ppe-support-bridge-fdb-port-offload.patch": {
        "drivers/net/ethernet/airoha/airoha_ppe.c",
    },
    "182-v7.4-net-airoha-grow-the-small-RX-rings.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.h",
    },
    "931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
        "drivers/net/ethernet/airoha/airoha_ppe.c",
    },
    "933-net-airoha-enable-tdma-pse-shared-buffer.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
        "drivers/net/ethernet/airoha/airoha_regs.h",
    },
    "939-01-net-airoha-preserve-tx-retry-frames.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
    },
    "947-net-airoha-initialize-lan-sram-congestion.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
        "drivers/net/ethernet/airoha/airoha_regs.h",
    },
    "947-net-airoha-initialize-wan-sram-congestion.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
    },
    "952-net-airoha-wire-rxcsum-feature-in-set-features.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
    },
    "953-net-airoha-reuse-skb-dev-on-scattered-rx-fragments.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
    },
    "951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch": {
        "include/net/flow_offload.h",
        "net/netfilter/nf_flow_table_offload.c",
        "net/netfilter/nf_flow_table_ip.c",
    },
    "996-net-airoha-export-dual-qdma-runtime-telemetry.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.h",
        "drivers/net/ethernet/airoha/airoha_eth.c",
        "drivers/net/ethernet/airoha/airoha_ppe_debugfs.c",
        "drivers/net/ethernet/airoha/airoha_ppe.c",
    },
    "996-z-net-airoha-count-rx-drop-descriptors.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
    },
    "996-net-airoha-fix-ipv6-bridge-smac.patch": {
        "drivers/net/ethernet/airoha/airoha_ppe.c",
    },
    "996-zz-net-airoha-export-read-only-gdm-port-map.patch": {
        "drivers/net/ethernet/airoha/airoha_ppe_debugfs.c",
        "drivers/net/ethernet/airoha/airoha_eth.c",
    },
    "997-netfilter-carry-skb-priority-through-flowtable.patch": {
        "include/net/netfilter/nf_flow_table.h",
        "include/net/flow_offload.h",
        "include/net/skb_qos_priority.h",
        "net/netfilter/nft_flow_offload.c",
        "net/netfilter/nf_flow_table_offload.c",
    },
    "998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
        "drivers/net/ethernet/airoha/airoha_ppe.c",
    },
    "934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch": {
        "drivers/net/ethernet/airoha/airoha_ppe.c",
    },
    "999-mt7530-trap-frames-to-conduit.patch": {
        "drivers/net/dsa/mt7530.c",
    },
    "1000-net-airoha-serialize-updmem-source-mac-writes.patch": {
        "drivers/net/ethernet/airoha/airoha_ppe.c",
    },
    "161-01-z-net-airoha-allocate-per-egress-ipv6-smac-slots.patch": {
        "drivers/net/ethernet/airoha/airoha_ppe.c",
        "drivers/net/ethernet/airoha/airoha_eth.h",
    },
    "161-02-v7.2-net-airoha-Move-airoha_qdma-pointer-in-airoha_gdm_de.patch": {
        "drivers/net/ethernet/airoha/airoha_eth.c",
        "drivers/net/ethernet/airoha/airoha_eth.h",
        "drivers/net/ethernet/airoha/airoha_ppe.c",
    },
}

EXPECTED_HUNKS = {
    "922-net-airoha-add-AN7581-PON-data-and-control-paths.patch": 16,
    "923-net-airoha-complete-AN7581-PON-GDM-control-and-TX-path.patch": 14,
    "925-net-airoha-add-PON-PPE-offload-metadata.patch": 16,
    "928-net-airoha-expose-PPE-bind-rate-threshold.patch": 2,
    "932-net-airoha-ppe-support-bridge-fdb-port-offload.patch": 5,
    "182-v7.4-net-airoha-grow-the-small-RX-rings.patch": 1,
    "931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch": 6,
    "933-net-airoha-enable-tdma-pse-shared-buffer.patch": 2,
    "939-01-net-airoha-preserve-tx-retry-frames.patch": 7,
    "947-net-airoha-initialize-lan-sram-congestion.patch": 3,
    "947-net-airoha-initialize-wan-sram-congestion.patch": 2,
    "952-net-airoha-wire-rxcsum-feature-in-set-features.patch": 2,
    "953-net-airoha-reuse-skb-dev-on-scattered-rx-fragments.patch": 1,
    "951-01-netfilter-preserve-bridge-fastpath-hop-limits.patch": 4,
    "996-net-airoha-export-dual-qdma-runtime-telemetry.patch": 14,
    "996-net-airoha-fix-ipv6-bridge-smac.patch": 3,
    "996-zz-net-airoha-export-read-only-gdm-port-map.patch": 5,
    "996-z-net-airoha-count-rx-drop-descriptors.patch": 2,
    "997-netfilter-carry-skb-priority-through-flowtable.patch": 5,
    "998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch": 3,
    "934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch": 3,
    "999-mt7530-trap-frames-to-conduit.patch": 1,
    "1000-net-airoha-serialize-updmem-source-mac-writes.patch": 3,
    "161-01-z-net-airoha-allocate-per-egress-ipv6-smac-slots.patch": 10,
    "161-02-v7.2-net-airoha-Move-airoha_qdma-pointer-in-airoha_gdm_de.patch": 33,
}

OFFSET_FREE_PATCHES = {
    "182-v7.4-net-airoha-grow-the-small-RX-rings.patch",
    "931-net-airoha-fix-wan-ipv6-pppoe-flow-offload.patch",
    "932-net-airoha-ppe-support-bridge-fdb-port-offload.patch",
    "933-net-airoha-enable-tdma-pse-shared-buffer.patch",
    "939-01-net-airoha-preserve-tx-retry-frames.patch",
    "947-net-airoha-initialize-lan-sram-congestion.patch",
    "947-net-airoha-initialize-wan-sram-congestion.patch",
    "952-net-airoha-wire-rxcsum-feature-in-set-features.patch",
    "953-net-airoha-reuse-skb-dev-on-scattered-rx-fragments.patch",
    "996-net-airoha-export-dual-qdma-runtime-telemetry.patch",
    "996-net-airoha-fix-ipv6-bridge-smac.patch",
    "996-z-net-airoha-count-rx-drop-descriptors.patch",
    "996-zz-net-airoha-export-read-only-gdm-port-map.patch",
}

STRICT_PATCHES = {
    "934-net-airoha-sync-mtu-and-updmem-across-all-ppes.patch",
    "998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch",
    "999-mt7530-trap-frames-to-conduit.patch",
    "1000-net-airoha-serialize-updmem-source-mac-writes.patch",
    "161-01-z-net-airoha-allocate-per-egress-ipv6-smac-slots.patch",
    "161-02-v7.2-net-airoha-Move-airoha_qdma-pointer-in-airoha_gdm_de.patch",
}

EXPECTED_NEW_FILES = {
    "922-net-airoha-add-AN7581-PON-data-and-control-paths.patch": "include/linux/airoha-eth.h",
    "997-netfilter-carry-skb-priority-through-flowtable.patch": "include/net/skb_qos_priority.h",
}


def main() -> int:
    if len(sys.argv) != 4:
        print(
            f"usage: {sys.argv[0]} PATCH_APPLICATION_LOG PATCH_DIR KERNEL_DIR",
            file=sys.stderr,
        )
        return 2

    log_path = Path(sys.argv[1])
    patch_dir = Path(sys.argv[2])
    kernel_dir = Path(sys.argv[3])
    if not log_path.is_file():
        print(f"::error::Patch application log not found: {log_path}", file=sys.stderr)
        return 2
    if not patch_dir.is_dir():
        print(f"::error::Staged patch directory not found: {patch_dir}", file=sys.stderr)
        return 2
    if not kernel_dir.is_dir():
        print(f"::error::Prepared kernel source directory not found: {kernel_dir}", file=sys.stderr)
        return 2

    log_text = log_path.read_text(encoding="utf-8", errors="replace")

    seen = set()
    strict_seen = set()
    patched_files = {name: set() for name in EXPECTED_FILES}
    logged_hunks = {name: 0 for name in EXPECTED_FILES}
    failures = []
    active = None

    if not re.search(r"^time: target/linux/prepare(?:#|\s)", log_text, re.M):
        failures.append("target/linux/prepare completion marker is missing from the apply log")

    for line_number, line in enumerate(log_text.splitlines(), 1):
        if line.startswith("Applying "):
            active = next((name for name in EXPECTED_FILES if name in line), None)
            if active:
                seen.add(active)
            continue

        if not active:
            continue

        if "[PATCH WRAPPER] strict fuzz=0:" in line:
            strict_seen.add(active)

        file_match = re.search(r"(?:patching|checking) file (.+?)\s*$", line)
        if file_match:
            patched_files[active].add(file_match.group(1).strip())

        if re.search(r"Hunk #\d+ FAILED", line):
            failures.append(f"{active}:{line_number}: {line.strip()}")
            continue

        hunk_match = re.search(r"Hunk #\d+ succeeded", line)
        if hunk_match:
            logged_hunks[active] += 1

        offset_match = re.search(
            r"Hunk #\d+ succeeded at \d+ \(offset ([+-]?\d+) lines?\)", line
        )
        if offset_match and active in OFFSET_FREE_PATCHES:
            offset = int(offset_match.group(1))
            if offset:
                failures.append(
                    f"{active}:{line_number}: non-zero hunk offset {offset}: {line.strip()}"
                )

        fuzz_match = re.search(r"Hunk #\d+ succeeded.*?with fuzz ([1-9]\d*)", line)
        if fuzz_match:
            failures.append(
                f"{active}:{line_number}: applied with fuzz {fuzz_match.group(1)}: {line.strip()}"
            )

        if re.search(
            r"(?:malformed patch|unexpected end of file|unexpectedly ends in middle of line|can't find file to patch|"
            r"saving rejects to file|"
            r"ignoring the trailing garbage)",
            line,
            re.I,
        ):
            failures.append(f"{active}:{line_number}: {line.strip()}")

    for name in STRICT_PATCHES:
        if name in seen and name not in strict_seen:
            failures.append(f"{name}: strict --fuzz=0 patch wrapper was not observed")

    for name, expected_files in EXPECTED_FILES.items():
        if name not in seen:
            failures.append(f"{name}: patch was not observed in the apply log")
            continue
        missing = expected_files - patched_files[name]
        for missing_file in sorted(missing):
            failures.append(f"{name}: expected target file not observed: {missing_file}")

    for name, new_file in EXPECTED_NEW_FILES.items():
        if name in seen and new_file not in patched_files[name]:
            failures.append(f"{name}: new file was not created in the apply log ({new_file})")

    for name, expected_count in EXPECTED_HUNKS.items():
        patch_path = patch_dir / name
        if not patch_path.is_file():
            failures.append(f"{name}: staged patch file is missing: {patch_path}")
            continue
        patch_text = patch_path.read_text(encoding="utf-8", errors="replace")
        declared_count = len(re.findall(r"^@@ ", patch_text, re.M))
        if declared_count != expected_count:
            failures.append(
                f"{name}: expected {expected_count} unified-diff hunks in staged patch, "
                f"found {declared_count}"
            )

    reject_files = sorted(kernel_dir.rglob("*.rej"))
    if reject_files:
        failures.append(
            "reject files remain in the prepared kernel tree: "
            + ", ".join(str(path.relative_to(kernel_dir)) for path in reject_files)
        )

    if failures:
        for failure in failures:
            print(f"::error::{failure}", file=sys.stderr)
        return 1

    for name in EXPECTED_FILES:
        print(
            f"[OK] {name}: {len(patched_files[name])} target file(s) observed; "
            f"{EXPECTED_HUNKS.get(name, 0)} declared unified-diff hunk(s) verified; "
            f"{logged_hunks[name]} offset confirmations logged"
        )
    for name, new_file in EXPECTED_NEW_FILES.items():
        print(f"[OK] {name}: created {new_file}")
    print("[OK] target/linux/prepare completed; no Hunk FAILED, fuzz application, or .rej files")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
