# AN7581 PPE Flow Offload: Reference Review and XG-040G-MD Test Plan

## Scope and source revisions

The target repository builds from `pbs05/ponwrt` commit `f6977f2947eb355b106470354feae3d14868fbdd` (Linux 6.18.60). The comparison repository is [wuziwei/ponwrt-ZN504-HG5585F](https://github.com/wuziwei/ponwrt-ZN504-HG5585F), whose current master snapshot reviewed here is [943daccd](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/943daccd07e31c73a31772f91bc10f7bd308076c). Its dedicated `feat/hg5585f-wed-npu-offload-6.18` branch is 12 commits behind master; use master for the current reference, not the older feature branch.

The reference project is a multi-board AN7581 build for ZN504/HG5585F and includes MT7916 Wi-Fi. Its board, DTS, firmware and wireless tuning are not directly transferable to XG-040G-MD. The two PPE patches below are the narrow changes judged relevant to XG-040G-MD's PPPoE WAN and `br-lan` egress.

## Relevant source changes imported

### Patch 931 — IPv6 PPPoE PPE correctness

Source: [reference commit eb0f261](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/eb0f26122c2d92f89ef47fa30c5ce0de4c4a70aa).

The patch addresses four related defects in the AN7581 PPE path:

- Prevents routed IPv6 packets from falling through to the bridge L2-subflow learning path when the routed entry is absent or not committed.
- Preserves `AIROHA_FOE_MAC_PPPOE_ID` when constructing IPv6 subflow entries.
- Skips unverified AN7581 NPU statistics access for IPv6 route entries (and native L2B entries).
- Adds 16 bytes of WAN/PPE frame-size headroom for PPPoE and VLAN encapsulation.

The statistics guard is not a replacement for the kernel `CONFIG_NET_AIROHA_FLOW_STATS` setting. This branch continues to keep the optional statistics feature disabled; patch 931 also makes the AN7581 IPv6 path safer if statistics instrumentation is enabled in a later experiment.

### Patch 932 — bridge-master egress resolution

Source: [initial implementation 8a5c64a](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/8a5c64affaef2f9c4f565b6241f673bb784a2c98), VLAN correction [b0ac32c](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/b0ac32c09986f9e57b7021d1a2471d8fbae8ab52), final patch content in [reference snapshot 943daccd](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/tree/943daccd07e31c73a31772f91bc10f7bd308076c).

When routed traffic exits through `br-lan`, the flowtable driver may receive the bridge master rather than a physical GDM/DSA port. The final reference patch resolves the forwarding path with `dev_fill_forward_path()` under RCU, takes a device reference on the bridge slave, validates the physical egress, and releases the reference. This is preferable to the initial `br_fdb_find_port()` approach because flowtable offload callbacks run in a lockless workqueue context and must not assume RTNL.

Both patches are stored under `patches/xg-040g-md/` and staged by `diy-part1.sh` into the pinned source's `target/linux/airoha/patches-6.18/` directory. Numeric patch ordering places them after the existing native-L2B patch 930.

## What the reference project's history says about enabling both switches

The reference repository's own history is particularly useful because it records an actual regression and subsequent fix:

1. [db7a5dc](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/db7a5dc33bfae23fa282682807948b380f9eeb65) initially enabled software and hardware flow offload together.
2. [ed4508d](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/ed4508d5cbaa56aa1f0a541f52166d0e9ee6cb98) then kept software flow offload enabled but disabled hardware PPE offload because of IPv6 PPPoE CDN packet loss/stalls.
3. [eb0f261](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/eb0f26122c2d92f89ef47fa30c5ce0de4c4a70aa) added patch 931 to address the AN7581 IPv6 PPPoE defects.
4. [1ed9c88](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/1ed9c88c94ca3b6ab476ea53630bb0ed91c55475) re-enabled both switches after adding protocol-aware steering; the current reference master documents the later full-dual-stack patch-931 configuration.
5. [8a5c64a](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/8a5c64affaef2f9c4f565b6241f673bb784a2c98) and [b0ac32c](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/b0ac32c09986f9e57b7021d1a2471d8fbae8ab52) added and corrected bridge-slave egress resolution.

The reference project's [README at the reviewed snapshot](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/blob/943daccd07e31c73a31772f91bc10f7bd308076c/README.md) claims that patches 931/932 enable IPv4+IPv6 PPE forwarding, gigabit line-rate at roughly 4% CPU, and a downstream hardware-offload rate above 90%. These are maintainer-reported measurements; raw iperf/packet-counter logs are not included in the cited README, so they are not independently reproduced here and are not a 2.5Gbps XG-040G-MD benchmark. The reference project does include the pure-wired ZN504XG-D (AN7581) profile, making its architecture a useful same-SoC reference, but its port topology and DTS differ from XG-040G-MD. Its [GitHub Actions build #46716045606](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/actions/runs/46716045606) completed successfully for the combined ZN504XG-D/HG5585F firmware source on 2026-12-01; that proves the reference source built, not that the measured PPE performance is independently verified. The same repository separately reports 5GHz Wi-Fi throughput around 1.1–1.2Gbps; that is a Wi-Fi test and must not be presented as WAN PPPoE/PPE throughput.

The important lesson is not simply “enable both.” The reference history shows that enabling hardware offload without the AN7581 IPv6 PPPoE fixes caused a real regression. The two imported patches address the most directly relevant reported defects, but XG-040G-MD still requires its own build and device validation.

## Latest upstream PSE / TDMA fix (2026-12-02)

The reference repository added [commit d3a1bdbe](https://github.com/wuziwei/ponwrt-ZN504-HG5585F/commit/d3a1bdbe0df270a60698161c352eeca580ef472b), titled “fix(airoha): enable PSE shared buffer for EN7581 TDMA flow control (PSE_FC_CFG BIT(23))”. It adds patch 948 in the reference tree. This XG-040G-MD overlay carries the same narrowly scoped change as local patch 933, staged after patches 931/932.

The patch defines `REG_FE_PSE_FC_CFG` as `0x0098` and `PSE_FC_TDMA_SHARE_DIS_MASK` as `BIT(23)`. In `airoha_fe_init()`, after `airoha_fe_vip_setup()` and before `airoha_fe_pse_ports_init()`, it clears that bit only when `airoha_is_7581(eth)` is true. The intended effect is to let PSE Port 7 (CDM4/TDMA) borrow pages from the shared PSE pool instead of remaining constrained by its per-port input-queue allocation.

The reference commit attributes the failure to bursty NPU Wi-Fi RX / 5GHz block-ack reordering, where Port 7 can hit its 128-page IQ cap and leave TDMA flow control stuck despite free shared pages. XG-040G-MD is a wired-only board and does not have that Wi-Fi workload. The SoC-gated register fix is still relevant to the shared EN7581 PSE implementation, but the specific reported trigger and expected benefit cannot be assumed on this board. Treat this as a candidate PSE robustness fix, not as a demonstrated throughput improvement. After a full build, verify boot, PON registration, PPPoE, sustained bidirectional traffic, IPTV/multicast, and PSE queue/drop counters. If any regression appears, remove patch 933 and compare against the same workload without it.

The source commit cites vendor SDK revision `lotusmomo/airoha_sdk@32b5aa356c2406edef8806aaf75451ff0a5286f2`; that provenance is recorded in the upstream patch header. It does not justify importing the reference project's Wi-Fi/WED, board DTS, or firmware changes.

## Deliberately deferred reference changes

- Patches 990 and 992–994 add WED/MT7916 WLAN integration or firmware compatibility. XG-040G-MD has no Wi-Fi device, so these are not selected.
- Patch 995 addresses a mailbox doorbell race reported with the vendor MT7916 98K Wi-Fi firmware. Do not apply it to the generic XG-040G-MD NPU firmware without reproducing the same mailbox failure.
- Patch 991 is now staged for the AN7581 profile. It replaces NPU-dependent PPE initialization with direct CPU register programming and adds explicit PPE initialized/deinitialized lifecycle gating. This is a hardware-specific initialization path; it must pass a clean full-series apply and kernel build before runtime use. The XG-040G-MD profile keeps optional NPU flow statistics disabled.

## Routed IPv6 ACK stalls: UPDMEM / SMAC audit (2026-12-14)

The routed IPv6 flow path is distinct from the IPv4 HNAPT path:

1. Linux `nf_flow_rule_route_ipv6()` emits Ethernet source-address mangles from the selected egress route.
2. `airoha_ppe_flow_offload_replace()` decodes those ETH mangle actions into `data.eth.h_source`.
3. `airoha_ppe_foe_entry_prepare()` writes an SMAC selector into the IPv6 FOE metadata; the actual MAC is resolved by PPE through UPDMEM.
4. The flow template is linked by `airoha_ppe_foe_flow_commit_entry()`; when the PPE learns the matching packet, `airoha_ppe_foe_insert_entry()` commits the hardware entry.
5. For the PON GDM egress case, local patch `999-01` uses the GDM port ID as the SMAC ID and programs that UPDMEM slot from the flow's egress source MAC.

This exposes two separate correctness requirements:

- **Writer serialization:** `airoha_ppe_init_upd_mem()` writes two words through shared per-PPE DATA/CTRL registers. The flowtable callback and netdev address setup can call this helper from different execution paths. They must not interleave the two-word update. Patch `1000` adds a dedicated leaf mutex around the complete all-PPE sequence; it deliberately does not acquire `flow_offload_mutex`, avoiding recursive lock ordering from QoS/open paths.
- **SMAC identity uniqueness:** `999-01` originally reused `port->id` for PON egress, allowing different source MACs on the same GDM port to overwrite one UPDMEM slot. Patch `1001` now implements per-egress identity allocation for AN7581 routed IPv6 GDM egress: `(eth, resolved GDM egress port, flow's actual egress source MAC from data.eth.h_source)` maps to one ID, identical identities share it with a reference count, and different MAC identities cannot overwrite one another. It reserves GDM slots 0..4 and the `0xf` keep-original selector, using dynamic IDs 5..14. The indexed writer programs every PPE before FOE commit. References are released on failed replace, flow destroy, PON mapping invalidation, and committed netdev MAC changes. Pool exhaustion fails closed with `-ENOSPC` rather than reusing a live slot. Patch `1000` remains the separate register-sequence serialization prerequisite.

The October 2026 upstream discussion for Nokia XG-040G-MD / AN7581 / GPON / PPPoE service-VLAN traffic reports the same broad symptom and identifies stale IPv6 egress source-MAC resolution as a cause. The discussion also rejects a naive per-port rewrite as a complete multi-VLAN solution because separate VLAN identities can overwrite the shared slot. This is strong corroborating evidence, not proof that every packet in the 2026-12-14 capture was lost for this exact reason.

### Important capture interpretation

A packet absent from `br-lan` and `pppoe-wan` captures may have bypassed those CPU capture hooks after PPE binding. That observation alone does not prove it was dropped at the PPE ingress. A stale or incorrect source MAC can instead cause a frame to leave the physical PON path and be discarded upstream. Confirm this by capturing the physical `pon0` egress with Ethernet headers (or using an external optical/Ethernet mirror where available), and compare the source MAC against the expected PON service MAC while reproducing HW=1. Also compare the source MAC used by a known-good HW=0 transfer.

### Patch 1000/1001 validation

Patches `1000` and `1001` are staged together. Patch `1001` uses the resolved `egress_dev` returned by `airoha_ppe_foe_entry_prepare()` and the flow's `data.eth.h_source`; it must not cast a PPPoE/VLAN `odev` private area to `struct airoha_gdm_dev`. Static hunk-count validation is not a substitute for applying the full Linux 6.18 series, compiling, and exercising the device. Validate them independently:

- Confirm the full Linux 6.18 patch series applies cleanly and the kernel compiles.
- The XG-040G-MD policy now requests `flow_offloading=1`, `flow_offloading_hw=1`, `fullcone=0`, and `packet_steering=0`. Keep mode B (`flow_offloading_hw=0`) as the immediate rollback profile if the device test detects loss or instability.
- With a test image, run repeated IPv6 downloads under HW=1 while repeatedly bringing the PON netdev up/down and exercising its MAC-address setup path; compare results against the unpatched image.
- Capture physical PON egress L2 headers and verify the source MAC is stable across all PPE-bound IPv6 flows.
- Test two simultaneous IPv6 egress identities with different source MACs on the same GDM port and confirm distinct SMAC IDs. Test identical identities sharing one ID, destroy flows one at a time, and confirm the slot is reusable only after the last reference is released.
- Exhaust all ten dynamic IDs (5..14) and confirm the next flow returns `-ENOSPC` without modifying any live slot.

## XG-040G-MD A/B test matrix

Use identical topology, PPPoE credentials, MTU, endpoint NICs, test duration and iperf3 parameters for each mode. Test from a clean reboot or flush existing conntrack state between modes so old entries do not contaminate the result.

| Mode | `flow_offloading` | `flow_offloading_hw` | Purpose |
|---|---:|---:|---|
| A | 0 | 0 | CPU forwarding baseline |
| B | 1 | 0 | Software flowtable only |
| C | 1 | 1 | Software flowtable plus PPE request |

For each mode, record:

- IPv4 PPPoE NAT and IPv6 PPPoE routed traffic separately.
- LAN-to-WAN and WAN-to-LAN throughput, one and multiple TCP streams, UDP loss/jitter, CPU per-core utilization and temperature.
- New-flow learning and steady-state throughput; inspect nft flowtables, conntrack `[OFFLOAD]`/`[HW_OFFLOAD]` flags, and PPE bind/entries counters.
- Repeated PPPoE redial, WAN link flap, reboot, DHCPv6/PD renewal, and at least 24-hour stability.
- VoIP call setup and long calls, IPTV VLAN/IGMP join/leave/channel changes, LLDP, and QoS shaping with offload enabled/disabled.

For a bridge-egress test, use a client behind `br-lan` and confirm that the bridge-slave patch allows eligible WAN-to-LAN flows to bind in PPE. A `[HW_OFFLOAD]` flag or an `in_hw` rule is not sufficient by itself: verify that PPE entries/counters advance and that payload packets arrive without loss or reordering.

Run the read-only snapshot helper after each mode:

```sh
/usr/sbin/xg040md-ppe-diagnostics.sh
```

The helper records UCI settings, nft flowtables, conntrack offload flags, PPE debugfs files, link/ethtool counters, softirqs, interrupts and relevant kernel logs. It does not change firewall or PPE state.

## Acceptance and rollback

Do not promote the configuration to the stable branch based on CI success or a single speed test. Require a successful full firmware build, successful XG-040G-MD boot, PPPoE/PON stability, repeatable bidirectional throughput, no material IPv6 loss, correct bridge egress binding, and clean VoIP/IPTV/IGMP behavior. If mode C regresses IPv6, VoIP, IPTV or packet ordering, revert to mode B while preserving the 931/932 source fixes for further diagnosis.

No reference-repository benchmark is a substitute for these XG-040G-MD measurements.


## Current `wuziwei/ponwrt-AN7581` cross-check (2026-12-17)

Reviewed the current AN7581 reference snapshot `80fcf6da838d11742a3f0ca2ccfe48ff1f418140` and compared its PPE patches with `fix/an7581-ppe-updmem-serialization`.

- The target branch already carries the routed IPv6 PPPoE fix (931), bridge-slave egress resolution (932), AN7581 direct CPU PPE initialization (991), all-PPE MTU/UPDMEM synchronization (local 934), cached FOE BIND-state restoration (local 935, equivalent to reference 998-02), AN7581 LAN fast-path correction (998-01), QDMA0 WRED (998-03), PCS fixes (998-05/06), and RX checksum / split-descriptor fixes (952/953).
- Reference 998-07 handles cross-ingress collisions in bridged L2 subflows. It is not a demonstrated cause of missing routed IPv4/IPv6 PPPoE FOE entries; defer it until a wired bridge collision is reproduced. The Wi-Fi roaming example in its description does not apply to the Wi-Fi-free XG-040G-MD.
- Reference 998-08 changes fallback MAC allocation when DT/NVMEM supplies no usable MAC. The observed XG-040G-MD GDM MAC addresses share the same OUI, so this condition is not currently indicated.
- The physical GDM TC callback chain is present in the Linux 6.18 driver and in the running kernel symbols: `ndo_setup_tc` → `TC_SETUP_FT` → `airoha_dev_setup_tc_block` → `airoha_ppe_setup_tc_block_cb` → `airoha_ppe_flow_offload_replace`. No missing physical-GDM callback has been established.
- The firewall4 patch 005 previously used `nft -c` as a per-device hardware probe. That only validates a check-mode nftables transaction and does not prove the driver accepts a committed TC flowtable bind. It could therefore admit virtual PPP/overlay devices such as `pppoe-wan` and `ztwfubezav`. The revised probe creates and immediately deletes a temporary flowtable per device, exercising the actual kernel bind/unbind path. Only devices whose driver accepts the bind remain in the hardware flowtable.
- This corrects a verified capability-probe defect, but it is not yet proof that it is the sole cause of the empty PPE table. The next device check must confirm that the production flowtable contains the physical GDM ports only, then observe callback/FOE binding under fresh IPv4 and IPv6 traffic.

Build #573 also exposed an incorrect new-line count in patch 1001's second SMAC hunk. Its header is corrected from `+1306,26` to `+1306,27`; the local patch validator is now run at the beginning of `diy-part1.sh` so malformed patch files fail before the rest of the preparation work.
