#!/usr/bin/env python3
"""Patch the pinned kenzok8 luci-app-adguardhome source before package indexing.

The package is fetched from a fixed upstream commit by
replace-luci-app-adguardhome.sh. Keep these fixes here so every firmware branch
receives the same reviewed runtime/UI behavior without carrying a fork.
"""
from pathlib import Path
import re
import sys


def replace_once(path: Path, old: str, new: str, label: str) -> None:
    data = path.read_text(encoding="utf-8")
    old_count = data.count(old)
    new_count = data.count(new)
    if old_count == 0 and (new_count == 1 or new == ""):
        print(f"[AdGuardHome] {label}: already patched")
        return
    if old_count != 1:
        raise SystemExit(
            f"[AdGuardHome] {label}: expected one original block, found {old_count}"
        )
    path.write_text(data.replace(old, new, 1), encoding="utf-8")
    print(f"[AdGuardHome] {label}: patched")


def patch_stop_forward_dnsmasq(path: Path) -> None:
    data = path.read_text(encoding="utf-8")
    marker = 'needle="server=\'$addr\'"'
    if marker in data:
        if "uci -q del_list dhcp.@dnsmasq[0].server=" not in data:
            raise SystemExit(
                "[AdGuardHome] stop_forward_dnsmasq(): partial/unknown patched state"
            )
        print("[AdGuardHome] stop_forward_dnsmasq(): already patched")
        return

    pattern = re.compile(r"(?ms)^stop_forward_dnsmasq\(\)\n\{\n.*?^\}\n")
    matches = list(pattern.finditer(data))
    if len(matches) != 1:
        raise SystemExit(
            f"[AdGuardHome] expected one stop_forward_dnsmasq() function; found {len(matches)}"
        )

    replacement = """stop_forward_dnsmasq()
{
\tlocal OLD_PORT="$1"
\tlocal addr="127.0.0.1#$OLD_PORT"
\tlocal before after needle

\t# Inspect every server-list entry; uci get may return only one list value.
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
    data = data[:matches[0].start()] + replacement + data[matches[0].end():]
    path.write_text(data, encoding="utf-8")
    print("[AdGuardHome] stop_forward_dnsmasq(): patched")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch-luci-app-adguardhome.py <path-to-init-script>")

    init_path = Path(sys.argv[1])
    if not init_path.is_file():
        raise SystemExit(f"AdGuardHome init script not found: {init_path}")

    package_dir = next(
        (parent for parent in init_path.parents
         if parent.name == "luci-app-adguardhome" and (parent / "Makefile").is_file()),
        None,
    )
    if package_dir is None:
        raise SystemExit(
            "cannot locate luci-app-adguardhome package root above the init script"
        )

    base_path = package_dir / "luasrc/model/cbi/AdGuardHome/base.lua"
    overview_path = package_dir / "luasrc/view/AdGuardHome/overview.htm"
    for required in (base_path, overview_path):
        if not required.is_file():
            raise SystemExit(f"required AdGuardHome source file not found: {required}")

    # Preserve the desired enabled state in UCI. Runtime process status belongs
    # on the dashboard and must not silently turn the CBI enabled flag off.
    replace_once(
        base_path,
        '''o.cfgvalue = function()
\treturn service_running() and "1" or "0"
end''',
        '''o.cfgvalue = function(self, section)
\treturn uci:get("AdGuardHome", section, "enabled") or "0"
end''',
        "enabled flag uses persistent UCI state",
    )

    # Keep old_* fields scalar UCI options, not DynamicList entries.
    for key in ("old_redirect", "old_port", "old_enabled"):
        replace_once(
            init_path,
            f'uci add_list AdGuardHome.@AdGuardHome[0].{key}="$'
            + ("redirect" if key == "old_redirect" else
               "AdGuardHome_PORT" if key == "old_port" else "enabled")
            + '" 2>/dev/null',
            f'uci set AdGuardHome.@AdGuardHome[0].{key}="$'
            + ("redirect" if key == "old_redirect" else
               "AdGuardHome_PORT" if key == "old_port" else "enabled")
            + '" 2>/dev/null',
            f"{key} remains a scalar UCI option",
        )

    # Do not report a redirect merely because the service start path was
    # entered. The marker is set only after a selected redirect mode is applied.
    replace_once(
        init_path,
        '''if [ "$enabled" = "1" ]; then
\t\techo -n "1" > /var/run/AdGredir
\telse
\t\techo -n "0" > /var/run/AdGredir
\tfi''',
        '''echo -n "0" > /var/run/AdGredir''',
        "redirect status starts as inactive",
    )

    # exchange must also run when dnsmasq DNS is already disabled (port=0).
    replace_once(
        init_path,
        '''if [ "$redirect" = "redirect" ]; then
\t\tset_iptable "$ipv6_server" "$tcp_server"
\telif [ "$redirect" = "dnsmasq-upstream" ]; then
\t\tset_forward_dnsmasq "$AdGuardHome_PORT"
\telif [ "$redirect" = "exchange" ] && [ "$(uci get dhcp.@dnsmasq[0].port 2>/dev/null)" = "53" ]; then
\t\tuse_port53
\tfi''',
        '''if [ "$redirect" = "redirect" ]; then
\t\tset_iptable "$ipv6_server" "$tcp_server"
\t\techo -n "1" > /var/run/AdGredir
\telif [ "$redirect" = "dnsmasq-upstream" ]; then
\t\tset_forward_dnsmasq "$AdGuardHome_PORT"
\t\techo -n "1" > /var/run/AdGredir
\telif [ "$redirect" = "exchange" ]; then
\t\t# Swap AGH/dnsmasq ports even when dnsmasq currently has port=0.
\t\tuse_port53
\t\tlocal active_dns_port
\t\tactive_dns_port="$(config_editor "dns.port" "" "$configpath" "1")"
\t\t[ "$active_dns_port" = "53" ] && echo -n "1" > /var/run/AdGredir
\tfi''',
        "exchange mode handles dnsmasq port=0",
    )

    # AdGuardHome v1.0.1 treats -p as a no-op. Persist the LuCI management
    # port in YAML's bind_port instead of passing the obsolete CLI argument.
    replace_once(
        init_path,
        '''ADDITIONAL_ARGS="-c $configpath -w $workdir"
\tconfig_get httpport $CONFIGURATION httpport 3000
\tADDITIONAL_ARGS="$ADDITIONAL_ARGS -p $httpport"''',
        '''config_get httpport $CONFIGURATION httpport 3000
\t[ -f "$configpath" ] && config_editor "bind_port" "$httpport" "$configpath"
\tADDITIONAL_ARGS="-c $configpath -w $workdir"''',
        "remove obsolete AdGuardHome -p argument",
    )

    patch_stop_forward_dnsmasq(init_path)

    # Remove the stale hard-coded 5553 navigation hint from the overview card.
    replace_once(
        overview_path,
        '''\t\t\t<div class="sub" id="adg-ov-redir-sub">
\t\t\t\t<%:配置「基础设置 → 5553 重定向」%>
\t\t\t</div>
''',
        "",
        "remove stale 5553 redirect hint",
    )
    replace_once(
        overview_path,
        "\tvar elRedirSub  = document.getElementById('adg-ov-redir-sub');\n",
        "",
        "remove unused redirect hint binding",
    )

    # Fail closed if any requested repair is missing from the resulting source.
    init_text = init_path.read_text(encoding="utf-8")
    base_text = base_path.read_text(encoding="utf-8")
    overview_text = overview_path.read_text(encoding="utf-8")
    required_checks = {
        "UCI-persistent enabled value": 'uci:get("AdGuardHome", section, "enabled") or "0"' in base_text,
        "scalar old_redirect": 'uci set AdGuardHome.@AdGuardHome[0].old_redirect="$redirect"' in init_text,
        "scalar old_port": 'uci set AdGuardHome.@AdGuardHome[0].old_port="$AdGuardHome_PORT"' in init_text,
        "scalar old_enabled": 'uci set AdGuardHome.@AdGuardHome[0].old_enabled="$enabled"' in init_text,
        "exchange port=0 path": 'elif [ "$redirect" = "exchange" ]; then' in init_text,
        "redirect status set after apply": 'active_dns_port="$(config_editor "dns.port" "" "$configpath" "1")"' in init_text,
        "obsolete -p removed": 'ADDITIONAL_ARGS="$ADDITIONAL_ARGS -p $httpport"' not in init_text,
        "stale overview hint removed": "配置「基础设置 → 5553 重定向」" not in overview_text,
        "overview binding removed": "adg-ov-redir-sub" not in overview_text,
    }
    failed = [name for name, ok in required_checks.items() if not ok]
    if failed:
        raise SystemExit("[AdGuardHome] verification failed: " + ", ".join(failed))

    print("[AdGuardHome] redirect state, UCI types, runtime args and overview text verified")


if __name__ == "__main__":
    main()
