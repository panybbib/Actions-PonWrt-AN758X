#!/usr/bin/env python3
"""Validate unified-diff hunk counts and newline termination for patch files."""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

HUNK_RE = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@(?:.*)$")


def fail(path: Path, line: int, message: str) -> None:
    raise ValueError(f"{path}:{line}: {message}")


def validate(path: Path) -> int:
    data = path.read_bytes()
    if not data:
        fail(path, 1, "empty patch file")
    if not data.endswith(b"\n"):
        fail(path, 1, "missing final newline")
    try:
        lines = data.decode("utf-8").splitlines()
    except UnicodeDecodeError as exc:
        fail(path, 1, f"not valid UTF-8: {exc}")

    hunks = 0
    i = 0
    last_old_end: int | None = None
    current_file: str | None = None
    while i < len(lines):
        if lines[i].startswith("--- "):
            current_file = lines[i][4:]
            last_old_end = None
            i += 1
            continue
        if lines[i].startswith("diff --git "):
            current_file = lines[i].split(" b/", 1)[-1]
            last_old_end = None
            i += 1
            continue

        match = HUNK_RE.match(lines[i])
        if not match:
            i += 1
            continue

        hunks += 1
        old_start = int(match.group(1))
        old_left = int(match.group(2) or "1")
        new_left = int(match.group(4) or "1")
        original_old_count = old_left
        original_new_count = new_left
        header_line = i + 1
        if last_old_end is not None and old_start < last_old_end:
            fail(
                path,
                header_line,
                f"out-of-order/overlapping hunk in {current_file or 'patch'}: "
                f"starts at old line {old_start} before previous hunk ends at {last_old_end}",
            )
        last_old_end = old_start + old_left
        i += 1

        while old_left or new_left:
            if i >= len(lines):
                fail(path, header_line, "hunk ends before its declared line counts are satisfied")
            line = lines[i]
            if line.startswith("@@ ") or line.startswith("--- ") or line.startswith("+++ ") or line.startswith("diff --git "):
                fail(path, i + 1, "new file/hunk header encountered before current hunk counts are satisfied")
            if line.startswith("\\ No newline at end of file"):
                i += 1
                continue
            if not line:
                fail(path, i + 1, "unprefixed blank line inside unified-diff hunk")
            prefix = line[0]
            if prefix == " ":
                old_left -= 1
                new_left -= 1
            elif prefix == "-":
                old_left -= 1
            elif prefix == "+":
                new_left -= 1
            else:
                fail(path, i + 1, f"invalid hunk line prefix {prefix!r}")
            if old_left < 0 or new_left < 0:
                fail(path, i + 1, "hunk contains more lines than declared")
            i += 1

        if old_left == original_old_count and new_left == original_new_count:
            fail(path, header_line, "empty hunk contains no additions or deletions")

        # Once the declared counts are consumed, another hunk body line is
        # almost always an under-counted hunk. Permit only normal diff section
        # boundaries, mail footer, and the no-newline marker.
        if i < len(lines):
            nxt = lines[i]
            if not nxt:
                lookahead = i
                while lookahead < len(lines) and not lines[lookahead]:
                    lookahead += 1
                if lookahead < len(lines) and (
                    HUNK_RE.match(lines[lookahead]) or
                    lines[lookahead].startswith("--- ") or
                    lines[lookahead].startswith("diff --git ")
                ):
                    fail(
                        path,
                        i + 1,
                        "unprefixed blank separator before the next hunk/file; "
                        "GNU patch can silently skip the following diff section",
                    )
            if (nxt.startswith(" ") or
                    (nxt.startswith("+") and not nxt.startswith("+++ ")) or
                    (nxt.startswith("-") and not nxt.startswith("--- "))):
                if not nxt.startswith("-- "):
                    fail(path, i + 1, "hunk contains additional body lines beyond its declared counts")

    if hunks == 0:
        fail(path, 1, "no unified-diff hunks found")
    return hunks


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="+", help="patch files and/or directories")
    args = parser.parse_args()

    files: list[Path] = []
    for item in args.paths:
        path = Path(item)
        if path.is_dir():
            files.extend(sorted(path.glob("*.patch")))
        elif path.is_file():
            files.append(path)
        else:
            print(f"[ERROR] patch path does not exist: {path}", file=sys.stderr)
            return 2

    if not files:
        print("[ERROR] no patch files found", file=sys.stderr)
        return 2

    total_hunks = 0
    try:
        for path in files:
            count = validate(path)
            total_hunks += count
            print(f"[OK] {path}: {count} hunk(s), counts and final newline valid")
    except ValueError as exc:
        print(f"[ERROR] {exc}", file=sys.stderr)
        return 1

    print(f"[OK] validated {len(files)} patch file(s), {total_hunks} unified-diff hunk(s)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
