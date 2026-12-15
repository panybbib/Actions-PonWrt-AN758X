# AN7581 dual-QDMA telemetry and MAC-aware HQoS

## Scope and invariants

Target: Nokia XG-040G-MD / AN7581. The AN7581DT package suffix still needs physical marking confirmation.

- QDMA0 serves LAN GDM devices; DTS reserves 32 MiB with 2 KiB payload buffers (16,384 expected buffers).
- QDMA1 serves WAN/PON GDM2; DTS reserves 16 MiB with 1 KiB payload buffers (16,384 expected buffers).
- Each engine has four QoS channels and each channel has eight QoS queues. Channel numbers are local to an engine.
- The kernel driver owns channel allocation and collision protection. A user-space shadow bitmap is not authoritative.
- PON T-CONT/LLID/GEM selection is a bearer contract and must never be overwritten by client classification.

## Stage A: read-only telemetry

The dashboard should show both engines separately and keep DTS-derived capacity separate from runtime state. Patch `996` adds the kernel telemetry source; actual register values and counter behaviour still require a successful firmware build and on-device validation.

Required read-only debugfs contract:

- /sys/kernel/debug/qdma/qdma0/status
- /sys/kernel/debug/qdma/qdma1/status

Patch `996` implements the read-only `/sys/kernel/debug/qdma/qdma0|qdma1/status` and `rings` nodes. Status reports driver-observed forwarding-buffer allocation, payload size, descriptor count/table allocation, LMGR initialization state/readback, live congestion thresholds, and the per-engine QoS channel bitmap. The `rings` node reports active TX/RX ring descriptor depth, queue occupancy, indices and monotonic counters. `rx_desc_done` counts RX descriptors consumed by NAPI; `rx_drop_desc` counts descriptor-level discard events at the driver's `free_frag` path. It is not a silicon-wide hardware overflow counter.

Per-ring telemetry is implemented as software-observed event accounting: TX completion descriptors are split by the hardware DROP bit; RX descriptor completion and driver discard events are counted at the actual NAPI paths. These counters are monotonic and reads do not clear them. The driver does not yet expose a verified silicon-global RX overflow counter, so do not label `rx_drop_desc` as hardware FIFO overflow.

These are non-destructive reads; the individual register fields and ring indices are sampled sequentially, not as one atomic hardware snapshot. The implementation deliberately avoids status registers with read-clear or write-one-to-clear semantics.

## Stage B: unified classifier and CPU path

Canonical identity is bridge domain + VLAN ID + MAC. IP, DHCP lease, ARP/ND neighbour, bridge FDB and conntrack are mutable bindings to this identity, not identity keys alone.

LAN egress selects QDMA0; PON/WAN egress selects QDMA1. Queue selection is 0..7 within a channel already selected by the driver/port/bearer. Patch `997` adds the single inline interface `skb_get_effective_qos_priority()` in `include/net/skb_qos_priority.h`. Patch `998` calls it from the CPU queue selector. The CPU path uses nonzero `skb->priority` first and falls back to IPv4/IPv6 DS-field precedence via `rt_tos2priority()` when priority is zero. The flowtable records the effective value, but marks it PPE-safe only when the first packet has an explicit nonzero `skb->priority`; Airoha rejects PPE offload otherwise. DS-field-only flows therefore remain on the software path rather than risking a stale hardware QID. Explicit priority is reduced modulo eight only when choosing the QID.

The zero value is treated as “no explicit skb priority”, not as an override. To explicitly select hardware queue 0, a classifier can use a nonzero priority divisible by eight (for example, `skb->priority=8`). DS-field fallback remains available to the CPU/software path, but is deliberately not accepted for Airoha PPE offload because the DS field can change packet-by-packet after the flow's initial classification. Explicit client priority must be assigned before the flowtable hook and remain stable in both directions and for the flow lifetime. The bidirectional flow object carries one symmetric priority, not separate upload/download priorities.

Channel allocation must be serialized and reconciled with the driver's per-QDMA bitmap. Do not allocate channels independently per GDM netdev.

## Stage C: PPE FOE path

CPU and PPE forwarding must consume the same classifier result. For routed/NAT upload, recover original client identity from conntrack original-direction tuple plus ingress neighbour/FDB/VLAN binding; never classify using post-NAT WAN source MAC.

Patch `997` stores the value returned by the common `skb_get_effective_qos_priority()` helper in `struct flow_offload` when nft creates the flow and copies it into both `flow_rule` directions. `priority_valid` is true only for an explicit nonzero `skb->priority`; patch `998` rejects PPE offload when that marker is false and consumes `rule->priority` for the FOE QID when true. The PPE builder carries the DS field separately for `AIROHA_FOE_IB2_DSCP`; it must not recompute or substitute that value for the shared QID priority. The PON path continues to derive QDMA channel and NBQ from the T-CONT/LLID mapping and GEM from the PON tag; only the eight-entry QID is supplied by the shared priority. The CPU PON descriptor path likewise keeps its PON channel/NBOQ/GEM selection and uses the priority only for `QUEUE_MASK`.

FOE create/replace/remove must obey flow_offload_mutex and flow-table lifetime rules. On MAC/VLAN/FDB changes, invalidate only affected FOEs. Ambiguous identities remain in software. The symmetric flow priority is suitable for a per-client class applied consistently in both directions; asymmetric per-direction policies must remain in software until the flow object and FOE installer support distinct priorities per direction.

Preserve QDMA engine selection, DSA port metadata, PON T-CONT/LLID/GEM and NBQ fields, and existing DS-field priority when no client policy applies.

## Acceptance tests

1. Cold boot: both SRAM pools initialize and status matches DTS reservations.
2. Simultaneous LAN and PON load: QDMA0/QDMA1 counters advance independently.
3. Saturate TX/RX rings; drop counters increment monotonically and reads do not clear them.
4. Two GDM netdevs sharing QDMA0 request the same channel: second allocation returns -EBUSY; same channel number on QDMA1 succeeds.
5. Set explicit skb priority values 1..7 and 8; confirm CPU queue index and both PPE FOE directions use the same QID. Test priority 0 with IPv4/IPv6 DS-field fallback on the CPU path and verify the flow remains software-forwarded.
6. Test PPPoE encapsulation: the CPU path still locates the inner network header and selects the same queue as the pre-encapsulation flowtable hook.
7. For GPON, confirm FOE QDMA channel/NBQ remain the configured T-CONT and GEM remains the configured GEM Port-ID while QID follows skb priority; repeat with EPON LLID channel mapping.
8. Confirm PON service/P-bit configurations that cannot resolve to one stable bearer still reject PPE offload.
9. NAT upload/download recover original client identity; unknown identity refuses PPE offload.
10. PON bearer remapping invalidates affected FOEs without corrupting bearer metadata.
11. Reboot, FDB move, VLAN change and DHCP renewal remove stale classifier/FOE state.

No per-MAC hardware QoS capability is active until these tests pass on XG-040G-MD.
