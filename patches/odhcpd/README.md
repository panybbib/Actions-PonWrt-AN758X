# odhcpd dynamic DHCPv6-PD pool

Pinned source:

- ImmortalWrt: `73bc086a62f951d96e5d7404f04c4d73e141cad2`
- odhcpd: `4580970dabfb289de57fe5297c0be6f578bb30d2`
- Package variant tested: `odhcpd-ipv6only`

## Configuration

Set the *netifd logical interface* that owns the delegated prefix on the serving LAN section:

```sh
uci set dhcp.lan.pd_source='wan_6'
uci commit dhcp
/etc/init.d/odhcpd restart
```

This is a logical interface name, not a Linux device name such as `pppoe-wan`.

## Implementation

The overlay changes six upstream files:

- `odhcpd.h` stores a runtime PD pool separately from the LAN address list, plus a persistent pool-enabled state and the optional source-interface setting.
- `config.c` parses and releases `pd_source` while preserving runtime pool state across the configuration reload boundary.
- `dhcpv6-ia.h` declares the address selector and pool-update interface.
- `dhcpv6-ia.c` uses the pool for IA_PD allocation, IA_PREFIX construction, REQUEST on-link validation, route installation/removal and reassignment after pool changes. IA_NA remains backed by `iface->addr6`.
- `ubus.c` reads the selected logical interface's top-level `ipv6-prefix` array from the existing netifd dump. It refreshes pools after interface addresses are applied and before DHCPv6 services are reloaded. Changes from an ignored PD-source interface still trigger a dump refresh. Removal of `pd_source` withdraws old routes before disabling the pool selector.
- `odhcpd.c` makes IA_PD lease enumeration use the same selector, so lease logs and state-file persistence do not enumerate LAN addresses for delegated-prefix leases.

The allocator reserves subnet-id zero for the router's own LAN /64. A pool is rejected if the LAN /64 is inside an upstream parent prefix at a non-zero subnet-id. Parent prefixes outside /33 through /63 are ignored because the existing allocator stores the /64 subnet-id in 32 bits. Multiple delegated parent prefixes can be represented; allocation capacity is limited by the most-specific active parent prefix.

Without `pd_source`, odhcpd retains its original address-based IA_PD behavior.

## Validation

The dedicated `odhcpd-package-check` job clones the pinned ImmortalWrt revision, stages the patch, runs the real package `prepare` target, builds the tools/target toolchain needed for package compilation, and compiles only `package/network/services/odhcpd`. It does not invoke `make world`, `target/linux/compile` or firmware image generation.

Runtime acceptance still requires verifying that the downstream router receives a distinct public /64, LAN retains its existing /64, routes point to the downstream link-local next hop on `br-lan`, and prefix changes/withdrawals remove stale routes.
