#!/usr/bin/env python3
"""Require the 997/998 QoS patches to apply without rejects or fuzz."""
from pathlib import Path
import re
import sys

EXPECTED_HUNKS = {
    "997-netfilter-carry-skb-priority-through-flowtable.patch": 6,
    "998-net-airoha-use-one-skb-priority-for-cpu-and-ppe.patch": 3,
}


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} PATCH_APPLICATION_LOG", file=sys.stderr)
        return 2

    log_path = Path(sys.argv[1])
    if not log_path.is_file():
        print(f"::error::Patch application log not found: {log_path}", file=sys.stderr)
        return 2

    counts = {name: 0 for name in EXPECTED_HUNKS}
    seen = set()
    failures = []
    active = None

    for line_number, line in enumerate(
        log_path.read_text(encoding="utf-8", errors="replace").splitlines(), 1
    ):
        if line.startswith("Applying "):
            active = next((name for name in EXPECTED_HUNKS if name in line), None)
            if active:
                seen.add(active)
            continue

        if not active:
            continue

        if re.search(r"Hunk #\d+ FAILED", line):
            failures.append(f"{active}:{line_number}: {line.strip()}")
            continue

        match = re.search(
            r"Hunk #\d+ succeeded(?: at \d+)?(?: with fuzz (\d+))?", line
        )
        if not match:
            continue

        counts[active] += 1
        fuzz = int(match.group(1) or 0)
        if fuzz:
            failures.append(
                f"{active}:{line_number}: applied with fuzz {fuzz}: {line.strip()}"
            )

    for name, expected in EXPECTED_HUNKS.items():
        if name not in seen:
            failures.append(f"{name}: patch was not observed in the apply log")
        if counts[name] != expected:
            failures.append(
                f"{name}: observed {counts[name]} applied hunks; expected {expected}"
            )

    if failures:
        for failure in failures:
            print(f"::error::{failure}", file=sys.stderr)
        return 1

    for name, count in counts.items():
        print(f"[OK] {name}: {count}/{EXPECTED_HUNKS[name]} hunks applied with fuzz=0")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
