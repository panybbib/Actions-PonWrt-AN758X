#!/usr/bin/env python3
import re
import sys
from pathlib import Path

patch_path = Path(sys.argv[1] if len(sys.argv) > 1 else "patches/odhcpd/100-dhcpv6-use-netifd-delegated-prefix-pool.patch")
expected = {
    "src/odhcpd.h", "src/config.c", "src/dhcpv6-ia.h",
    "src/dhcpv6-ia.c", "src/ubus.c", "src/odhcpd.c",
}
data = patch_path.read_text(encoding="utf-8")
found = set(re.findall(r"^diff --git a/(src/[^ ]+) b/src/[^ ]+$", data, re.M))
if found != expected:
    raise SystemExit(f"odhcpd patch file set mismatch: missing={sorted(expected-found)}, extra={sorted(found-expected)}")

for token in (
    "pd_source",
    "pd_pool_enabled",
    "dhcpv6_ia_get_addrs",
    "dhcpv6_ia_update_pd_pool",
    "pd_pool_conflicts_lan",
    "handle_pd_pool_change",
    "refresh_pd_pools",
):
    if token not in data:
        raise SystemExit(f"odhcpd PD patch is missing required lifecycle token: {token}")

print("[OK] odhcpd PD overlay modifies all six source files and contains pool lifecycle hooks.")
