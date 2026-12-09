# AN7581 dual-QDMA telemetry and MAC-aware HQoS

## Scope and invariants

Target: Nokia XG-040G-MD / AN7581. The AN7581DT package suffix still needs physical marking confirmation.

- QDMA0 serves LAN GDM devices; DTS reserves 32 MiB with 2 KiB payload buffers (16,384 expected buffers).
- QDMA1 serves WAN/PON GDM2; DTS reserves 16 MiB with 1 KiB payload buffers (16,384 expected buffers).
- Each engine has four QoS channels and each channel has eight QoS queues. Channel numbers are local to an engine.
- The kernel driver owns channel allocation and collision protection. A user-space shadow bitmap is not authoritative.
- PON T-CONT/LLID/GEM selection is a bearer contract and must never be overwritten by client classification.

## Stage A: read-only telemetry

The dashboard reports both engines separately. DTS-derived capacity is shown separately from runtime state. Until the kernel exports telemetry, initialization is unknown and per-ring counters are unavailable.

Required read-only debugfs contract:

- /sys/kernel/debug/airoha/qdma/qdma0/status
- /sys/kernel/debug/airoha/qdma/qdma1/status

Each engine status should report reserved-memory discovery, payload size, forwarding-buffer count, descriptor allocation and initialization result, LMGR init completion, congestion threshold readback, and channel allocation bitmap.

Per-ring telemetry should expose 32 TX and 32 RX slots per engine, descriptor count, queued count, cumulative TX descriptor DROP observations, and RX overflow/error counters. Counters must increment at actual descriptor completion/error sites and be monotonic across reads. Do not infer hardware overflow from generic netdev rx_dropped.

Register snapshots must be serialized with driver updates and must not clear write-one-to-clear status as a side effect.

## Stage B: unified classifier and CPU path

Canonical identity is bridge domain + VLAN ID + MAC. IP, DHCP lease, ARP/ND neighbour, bridge FDB and conntrack are mutable bindings to this identity, not identity keys alone.

LAN egress selects QDMA0; PON/WAN egress selects QDMA1. Queue selection is 0..7 within a channel already selected by the driver/port/bearer. CPU classification must set skb priority or queue mapping before ndo_select_queue while preserving DSA port and PON bearer metadata.

Channel allocation must be serialized and reconciled with the driver's per-QDMA bitmap. Do not allocate channels independently per GDM netdev.

## Stage C: PPE FOE path

CPU and PPE forwarding must consume the same classifier result. For routed/NAT upload, recover original client identity from conntrack original-direction tuple plus ingress neighbour/FDB/VLAN binding; never classify using post-NAT WAN source MAC.

FOE create/replace/remove must obey flow_offload_mutex and flow-table lifetime rules. On MAC/VLAN/FDB changes, invalidate only affected FOEs. Ambiguous identities remain in software.

Preserve QDMA engine selection, DSA port metadata, PON T-CONT/LLID/GEM and NBQ fields, and existing DS-field priority when no client policy applies.

## Acceptance tests

1. Cold boot: both SRAM pools initialize and status matches DTS reservations.
2. Simultaneous LAN and PON load: QDMA0/QDMA1 counters advance independently.
3. Saturate TX/RX rings; drop counters increment monotonically and reads do not clear them.
4. Two GDM netdevs sharing QDMA0 request the same channel: second allocation returns -EBUSY; same channel number on QDMA1 succeeds.
5. Identical client flow through CPU and PPE paths gets identical channel/QID.
6. NAT upload/download recover original client identity; unknown identity refuses PPE offload.
7. PON bearer remapping invalidates affected FOEs without corrupting bearer metadata.
8. Reboot, FDB move, VLAN change and DHCP renewal remove stale classifier/FOE state.

No per-MAC hardware QoS capability is active until these tests pass on XG-040G-MD.