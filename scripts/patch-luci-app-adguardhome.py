#!/usr/bin/env python3
"""Apply the reviewed dnsmasq-upstream cleanup fix to the pinned AdGuardHome package."""
from pathlib import Path
import re
import sys

if len(sys.argv) != 2:
    raise SystemExit("usage: patch-luci-app-adguardhome.py <path-to-init-script>")

path = Path(sys.argv[1])
if not path.is_file():
    raise SystemExit(f"AdGuardHome init script not found: {path}")

text = path.read_text(encoding="utf-8")
marker = "uci -q show dhcp 2>/dev/null | grep -F 'dhcp.@dnsmasq[0].server='"
if marker in text:
    print("[AdGuardHome] dnsmasq upstream cleanup fix already present")
    raise SystemExit(0)

pattern = re.compile(r"(?ms)^stop_forward_dnsmasq\(\)\n\{\n.*?^\}\n")
matches = list(pattern.finditer(text))
if len(matches) != 1:
    raise SystemExit(f"expected exactly one stop_forward_dnsmasq() function; found {len(matches)}")

replacement = """stop_forward_dnsmasq()
{
\tlocal OLD_PORT="$1"
\tlocal addr="127.0.0.1#$OLD_PORT"
\tlocal before after needle

\t# uci get may expose only one value from a list. Inspect every server
\t# entry so a stale AGH upstream cannot survive a mode switch to exchange.
\tneedle="server='$addr'"
\tbefore="$(uci -q show dhcp 2>/dev/null | grep -F 'dhcp.@dnsmasq[0].server=' || true)"

\twhile :; do
\t\tlocal current
\t\tcurrent="$(uci -q show dhcp 2>/dev/null | grep -F 'dhcp.@dnsmasq[0].server=' || true)"
\t\tprintf '%s\\n' "$current" | grep -Fq "$needle" || break
\t\tuci -q del_list dhcp.@dnsmasq[0].server="$addr" 2>/dev/null || break
\t\tafter="$(uci -q show dhcp 2>/dev/null | grep -F 'dhcp.@dnsmasq[0].server=' || true)"
\t\t[ "$after" = "$current" ] && break
\tdone

\tafter="$(uci -q show dhcp 2>/dev/null | grep -F 'dhcp.@dnsmasq[0].server=' || true)"
\t[ "$before" = "$after" ] && return 0

\tif [ -z "$after" ]; then
\t\tuci -q set dhcp.@dnsmasq[0].resolvfile=/tmp/resolv.conf.d/resolv.conf.auto 2>/dev/null
\t\tuci -q delete dhcp.@dnsmasq[0].noresolv 2>/dev/null
\tfi
\tuci commit dhcp
\t/etc/init.d/dnsmasq restart
}
"""
text = text[:matches[0].start()] + replacement + text[matches[0].end():]
path.write_text(text, encoding="utf-8")
check = path.read_text(encoding="utf-8")
if marker not in check or "uci -q del_list dhcp.@dnsmasq[0].server=" not in check:
    raise SystemExit("failed to verify patched stop_forward_dnsmasq()")
print("[AdGuardHome] Patched stop_forward_dnsmasq(): remove stale upstream from all dnsmasq server-list entries")
