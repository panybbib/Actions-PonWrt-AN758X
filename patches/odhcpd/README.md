# odhcpd dynamic DHCPv6-PD pool patch

This overlay patches the odhcpd source pinned by the current ImmortalWrt base:

- ImmortalWrt commit: \`73bc086a62f951d96e5d7404f04c4d73e141cad2\`
- odhcpd commit: \`4580970dabfb289de57fe5297c0be6f578bb30d2\`
- Installed package version expected on the router: \`2026.11.17~4580970d-r1\`

## Configuration

The DHCPv6-serving interface selects the netifd logical interface that owns the delegated prefix:

\`\`\`sh
uci set dhcp.lan.pd_source='wan_6'
uci commit dhcp
/etc/init.d/odhcpd restart
\`\`\`

The source is an exact logical interface name from \`ubus call network.interface dump\`; it is not a Linux device name such as \`pppoe-wan\`.

## Design

- \`ubus.c\` consumes the existing netifd dump and its top-level \`ipv6-prefix\` array. No shell polling, new ubus connection, or netlink route monitor is added.
- The PD pool is refreshed from the netifd dump callback after \`odhcpd_reload()\` has rebuilt the serving interfaces. This keeps the \`update_pd_pool()\` call reachable in both the \`ipv6only\` and full package variants.
- \`config.c\` parses the optional \`pd_source\` option. The runtime PD pool is kept outside the config region cleared by \`clean_interface()\`, and is freed when an interface is destroyed.
- \`dhcpv6-ia.c\` separates IA_PD's prefix source from IA_NA's on-link address list. Allocation, response construction, on-link validation, and route installation all use the selected PD pool.
- Prefix updates remove routes using the old pool before replacing it, then retain or reassign leases against the new pool. A missing/expired upstream prefix removes stale delegated routes and bindings.
- The allocator continues to reserve subnet-id zero for the router's own LAN /64. The netifd parser refuses a pool if it detects that the local LAN /64 lies inside the pool at a nonzero subnet-id.
- With no \`pd_source\` configured, odhcpd retains its original address-based IA_PD behaviour.

## Lifecycle review

\`dhcpv6.c\` does not need a code change: \`dhcpv6_setup_interface()\` already tears down/recreates the DHCPv6 socket and calls \`dhcpv6_ia_setup_interface()\`. The IA setup routine creates the border assignment and reads the currently loaded pool. The netifd dump is refreshed by the existing ubus subscriber; \`handle_dump()\` invokes \`odhcpd_reload()\`, which parses UCI, applies the network dump, and only then calls \`reload_services()\`. A SIGHUP follows the same reload path.

## Validation status

This is a source patch, not proof of a successful build or device behaviour. The branch build must confirm patch application and compilation. Runtime acceptance must verify:

1. CR6609 receives IA_NA and a distinct public IA_PD /64.
2. PonWrt LAN retains its existing /64 and continues SLAAC/RA.
3. A route for the delegated /64 points to CR6609's WAN link-local next hop on br-lan.
4. Prefix renew, prefix change, source down/up, and prefix withdrawal remove/update routes without stale leases.
5. No NAT66 or address assignment of the upstream /60 to br-lan is introduced.
