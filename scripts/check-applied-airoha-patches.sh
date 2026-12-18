#!/usr/bin/env bash
set -Eeuo pipefail
OPENWRT_DIR="${1:-$PWD}"
die() { echo "::error::$*" >&2; exit 1; }
require_marker() {
  local file="$1" marker="$2" label="$3"
  grep -Fq -- "$marker" "$file" || die "Applied kernel tree is missing $label ($marker in $file)"
}
[ -d "$OPENWRT_DIR/build_dir" ] || die "OpenWrt build_dir does not exist: $OPENWRT_DIR/build_dir"
ETH_FILE="$(find "$OPENWRT_DIR/build_dir" -type f -path '*/drivers/net/ethernet/airoha/airoha_eth.c' -print -quit)"
[ -n "$ETH_FILE" ] || die "Prepared Linux source not found; make target/linux/prepare must run first"
KERNEL_DIR="${ETH_FILE%/drivers/net/ethernet/airoha/airoha_eth.c}"
DRIVER_DIR="$KERNEL_DIR/drivers/net/ethernet/airoha"
NPU="$DRIVER_DIR/airoha_npu.c"
PPE="$DRIVER_DIR/airoha_ppe.c"
DEBUGFS="$DRIVER_DIR/airoha_ppe_debugfs.c"
REGS="$DRIVER_DIR/airoha_regs.h"
OFFLOAD="$KERNEL_DIR/include/linux/soc/airoha/airoha_offload.h"
PON_API="$KERNEL_DIR/include/linux/airoha-eth.h"
FLOW_RULE="$KERNEL_DIR/include/net/flow_offload.h"
FLOWTABLE="$KERNEL_DIR/include/net/netfilter/nf_flow_table.h"
NFT_FLOW="$KERNEL_DIR/net/netfilter/nft_flow_offload.c"
QOS_HEADER="$KERNEL_DIR/include/net/skb_qos_priority.h"
FLOW_OFFLOAD="$KERNEL_DIR/net/netfilter/nf_flow_table_offload.c"
FLOW_IP="$KERNEL_DIR/net/netfilter/nf_flow_table_ip.c"
ETH_HEADER="$DRIVER_DIR/airoha_eth.h"
PCS_COMMON="$KERNEL_DIR/drivers/net/pcs/airoha/pcs-airoha-common.c"
PCS_RECOVERY="$KERNEL_DIR/drivers/net/pcs/airoha/pcs-airoha-recovery.c"
MT7530="$KERNEL_DIR/drivers/net/dsa/mt7530.c"
USB_PHY="$KERNEL_DIR/drivers/phy/airoha/phy-airoha-usb.c"
UDP_OFFLOAD="$KERNEL_DIR/net/ipv4/udp_offload.c"
IPMR="$KERNEL_DIR/net/ipv4/ipmr.c"
CLK="$KERNEL_DIR/drivers/clk/clk-en7523.c"
for file in "$NPU" "$PPE" "$DEBUGFS" "$REGS" "$OFFLOAD" "$PON_API" "$FLOW_RULE" "$FLOWTABLE" "$NFT_FLOW" "$QOS_HEADER" "$FLOW_OFFLOAD" "$FLOW_IP" "$ETH_HEADER" "$PCS_COMMON" "$PCS_RECOVERY" "$MT7530" "$USB_PHY" "$UDP_OFFLOAD" "$IPMR" "$CLK"; do
  [ -s "$file" ] || die "Expected patched kernel source file is missing: $file"
done
require_marker "$ETH_FILE" 'phylink_disconnect_phy(dev->phylink);' 'official 310-10 phylink teardown'
require_marker "$ETH_FILE" 'airoha_qdma_is_pon_control' 'AN7581 PON control RX path'
require_marker "$ETH_FILE" 'airoha_qdma_init_lan_sram_congestion(qdma);' 'AN7581 LAN SRAM congestion call'
require_marker "$ETH_FILE" 'airoha_qdma_init_wan_sram_congestion(qdma);' 'AN7581 WAN SRAM congestion call'
require_marker "$ETH_FILE" 'PSE_FC_TDMA_SHARE_DIS_MASK' 'EN7581 TDMA shared-buffer control'
require_marker "$REGS" 'REG_TXQ_DYN_TOTAL_THR' 'QDMA dynamic threshold register definitions'
require_marker "$REGS" 'REG_FE_PSE_FC_CFG' 'PSE flow-control register definition'
require_marker "$REGS" 'PSE_FC_TDMA_SHARE_DIS_MASK' 'PSE TDMA share-disable bit definition'
require_marker "$PON_API" 'struct airoha_pon_link_ops' 'PON link-operations interface'
require_marker "$NPU" 'dmam_alloc_coherent' 'coherent NPU mailbox buffer from upstream 924'
require_marker "$NPU" 'AIROHA_NPU_MBOX_TIMEOUT_US' 'bounded NPU mailbox wait from 926'
require_marker "$NPU" 'fw_version_show' 'NPU firmware sysfs attribute'
require_marker "$NPU" 'num_cores_show' 'NPU initialized-core-count sysfs attribute'
require_marker "$NPU" 'dma_wmb();' 'NPU mailbox write barrier'
require_marker "$NPU" 'dma_rmb();' 'NPU mailbox read barrier'
require_marker "$OFFLOAD" 'fw_version_valid' 'cached NPU firmware-version state'
require_marker "$DEBUGFS" 'smac_id=%u' 'IPv6 source-MAC selector display'
require_marker "$DEBUGFS" 'pppoe_sid=%u' 'IPv6 PPPoE session-ID display'
require_marker "$PPE" 'AIROHA_FOE_MAC_PPPOE_ID' 'IPv6 PPPoE metadata preservation'
require_marker "$PPE" 'airoha_ppe_resolve_bridge_port' 'lockless bridge port resolver'
require_marker "$PPE" 'dev_fill_forward_path' 'bridge forwarding-path lookup'
require_marker "$PPE" 'rule->is_bridge || offload_type == PPE_PKT_TYPE_BRIDGE' 'PPE bridge-originated TTL handling'
require_marker "$FLOW_RULE" 'is_bridge;' 'bridge provenance in flow_rule'
require_marker "$FLOW_OFFLOAD" 'flow_rule->rule->is_bridge = true;' 'bridge flow-rule provenance assignment'
require_marker "$FLOW_IP" 'if (flow_table->type->family != NFPROTO_BRIDGE)' 'bridge software hop-limit guard'
require_marker "$DEBUGFS" 'airoha_ppe_debugfs_bind_rate_show' 'PPE bind-rate debugfs control'
require_marker "$ETH_FILE" 'atomic64_inc(&q->rx_desc_done);' 'per-ring RX descriptor completion counter'
require_marker "$ETH_FILE" 'atomic64_inc(&q->rx_drop_desc);' 'per-ring RX descriptor drop counter'
require_marker "$ETH_FILE" 'qdma->lmgr_init_done = !(qdma->lmgr_init_cfg & LMGR_INIT_START);' 'QDMA LMGR initialization completion state'
require_marker "$DEBUGFS" 'airoha_qdma_debugfs_status_show' 'read-only dual-QDMA status export'
require_marker "$DEBUGFS" 'airoha_qdma_debugfs_rings_show' 'read-only per-ring counters export'
require_marker "$DEBUGFS" 'debugfs_create_dir("qdma", NULL)' 'dual-QDMA debugfs root'
require_marker "$ETH_FILE" 'skb_get_effective_qos_priority(skb) % AIROHA_NUM_QOS_QUEUES' 'CPU QDMA queue uses the shared inline priority policy'
require_marker "$ETH_FILE" '#include <net/skb_qos_priority.h>' 'CPU driver includes the shared priority header'
require_marker "$PPE" 'if (!rule->priority_valid)' 'PPE rejects DS-field-only flows without stable explicit priority'
require_marker "$PPE" 'FIELD_PREP(AIROHA_FOE_QID, priority)' 'PPE maps shared priority to FOE QID'
require_marker "$PPE" 'priority = priority % AIROHA_NUM_QOS_QUEUES;' 'PPE bounds the QID to eight hardware queues'
require_marker "$NFT_FLOW" 'skb_get_effective_qos_priority(pkt->skb)' 'netfilter flowtable uses the shared inline priority policy'
require_marker "$NFT_FLOW" '#include <net/skb_qos_priority.h>' 'netfilter flowtable includes the shared priority header'
require_marker "$QOS_HEADER" 'static inline u32 skb_get_effective_qos_priority' 'shared effective skb priority interface'
require_marker "$QOS_HEADER" 'ipv4_get_dsfield(iph)' 'shared IPv4 DS-field fallback'
require_marker "$QOS_HEADER" 'ipv6_get_dsfield(ipv6h)' 'shared IPv6 DS-field fallback'
require_marker "$NFT_FLOW" 'flow->priority_valid = !!pkt->skb->priority;' 'netfilter marks only explicit skb priority as PPE-safe'
require_marker "$FLOW_OFFLOAD" 'flow_rule->rule->priority = flow->priority;' 'flow priority copied into directional flow rules'
require_marker "$FLOW_OFFLOAD" 'flow_rule->rule->priority_valid = flow->priority_valid;' 'flow priority validity copied into rules'
require_marker "$FLOWTABLE" 'priority_valid;' 'flow object stores priority validity'
require_marker "$FLOW_RULE" 'priority_valid;' 'flow rule stores priority validity'
require_marker "$PPE" 'FIELD_GET(AIROHA_PON_QDMA_TCONT_MASK,' 'PPE PON channel remains T-CONT/LLID-derived'
require_marker "$PPE" 'FIELD_PREP(AIROHA_FOE_IB2_NBQ, channel)' 'PPE PON NBQ remains bearer-derived'
require_marker "$PPE" 'FIELD_GET(AIROHA_PON_QDMA_GEM_MASK, pon_tag)' 'PPE GEM metadata remains bearer-derived'
require_marker "$PPE" 'FIELD_PREP(AIROHA_FOE_IB2_DSCP, dsfield)' 'PPE DSCP metadata remains separate from shared QID priority'
require_marker "$ETH_FILE" 'nboq = channel;' 'CPU PON descriptor NBOQ remains bearer-derived'
require_marker "$ETH_FILE" 'if (airoha_get_dsa_tag(skb, owner_netdev, &tag))' 'QDMA TX preserves DSA skb state on ring backpressure'
require_marker "$ETH_FILE" 'dev_core_stats_tx_dropped_inc(owner_netdev);' 'software TX drops reach netdev core statistics'
require_marker "$ETH_FILE" 'CHECKSUM_NONE' 'RXCSUM-disabled traffic uses software checksum validation'
require_marker "$ETH_FILE" 'netdev = q->skb->dev;' 'scattered RX fragments retain original skb netdev'
require_marker "$ETH_FILE" 'airoha_fe_wr(eth, REG_FE_PSE_QUEUE_CFG_WR' 'PSE queue reads use an explicit selector'
require_marker "$ETH_HEADER" 'fallback_mac_base_valid' 'multi-GDM fallback MAC base is controller-scoped'
require_marker "$PCS_COMMON" 'FIELD_GET(AIROHA_SCU_PRODUCT_ID, val) < 0x3' 'AN7581 E2 silicon manual RX calibration'
require_marker "$MT7530" 'mt7530_mdio_predeassert_phy_resets' 'MT7530 external PHY reset lines are released before MDIO scan'
require_marker "$USB_PHY" 'AIROHA_SCU_SSUSB_HSGMII_SEL' 'USB1 SerDes selects HSGMII for Ethernet PCS modes'
require_marker "$PCS_COMMON" 'airoha_pcs_config_failed' 'PCS configuration errors remain visible to phylink'
require_marker "$PCS_COMMON" 'airoha_pcs_recovery_init' 'AN7581 HSGMII recovery worker initialization'
require_marker "$PCS_RECOVERY" 'AIROHA_PCS_RECOVERY_TRIES' 'bounded HSGMII recovery retry/cooldown'
require_marker "$UDP_OFFLOAD" 'ipv4_change_dsfield(iph2, 0, iph->tos)' 'UDP fraglist IPv4 DS-field propagation'
require_marker "$UDP_OFFLOAD" 'ipv6_change_dsfield(iph2, 0, ipv6_get_dsfield(iph))' 'UDP fraglist IPv6 DS-field propagation'
require_marker "$IPMR" 'skb_gso_validate_network_len(skb, mtu - encap)' 'IPv4 multicast GSO MTU validation'
require_marker "$CLK" 'mdelay(2)' 'AN7581 PCI clock disable does not sleep in atomic context'
require_marker "$PPE" 'airoha_ppe_an7581_hw_init' 'AN7581 direct CPU PPE initialization'
require_marker "$PPE" 'airoha_ppe_foe_l2_claim' 'cross-ingress L2 collision guard'
require_marker "$REGS" 'TXQ_CNGST_WRED_EN' 'AN7581 QDMA0 hardware WRED enable'
require_marker "$ETH_FILE" 'REG_TXQ_WRED_NORM_CFG' 'AN7581 QDMA0 WRED threshold configuration'
if grep -Fq 'airoha_ppe_debugfs_config_show' "$DEBUGFS"; then
  die "Temporary PPE register-dump debugfs node must not be present"
fi
PON_SOURCE="$OPENWRT_DIR/feeds/pon_userspace/airoha-pon-daemons/src/src"
PON_CTC="$PON_SOURCE/oam/ctc.rs"
PON_MIB="$PON_SOURCE/omci/mib.rs"
PON_SCHEMA="$PON_SOURCE/omci/schema.rs"
for file in "$PON_CTC" "$PON_MIB" "$PON_SCHEMA"; do
  [ -s "$file" ] || die "Prepared PON userspace source file missing: $file"
done
require_marker "$PON_CTC" 'MAX_VLAN_OBJECTS: usize = 32;' 'CTC multi-instance VLAN retention'
require_marker "$PON_MIB" 'CLASS_VENDOR_65346' 'Huawei OMCI vendor managed entities'
require_marker "$PON_MIB" 'mib.insert(CLASS_ANI_G, 1, ani_g);' 'ANI-G instance with local T-CONT capacity'
require_marker "$PON_SCHEMA" 'CLASS_CUC_ONU_CAPABILITY' 'Huawei/CTC ONU capability entities'
python3 - "$NPU" "$FLOW_IP" "$ETH_FILE" "$NFT_FLOW" "$PPE" "$FLOW_OFFLOAD" "$QOS_HEADER" <<'PY'
from pathlib import Path
import sys
npu = Path(sys.argv[1]).read_text(encoding="utf-8")
flow_ip = Path(sys.argv[2]).read_text(encoding="utf-8")
eth = Path(sys.argv[3]).read_text(encoding="utf-8")
nft_flow = Path(sys.argv[4]).read_text(encoding="utf-8")
ppe = Path(sys.argv[5]).read_text(encoding="utf-8")
flow_offload = Path(sys.argv[6]).read_text(encoding="utf-8")
qos_header = Path(sys.argv[7]).read_text(encoding="utf-8")

def function_body(source, signature):
    start = source.find(signature)
    if start < 0:
        raise SystemExit(f"ERROR: missing function {signature}")
    end = source.find("\n}\n", start)
    if end < 0:
        raise SystemExit(f"ERROR: cannot delimit {signature}")
    return source[start:end + 2]

if "#include <net/skb_qos_priority.h>" not in eth or "#include <net/skb_qos_priority.h>" not in nft_flow:
    raise SystemExit("ERROR: CPU and flowtable do not include the same shared priority header")
if "skb_get_effective_qos_priority(skb) % AIROHA_NUM_QOS_QUEUES" not in eth:
    raise SystemExit("ERROR: CPU ndo_select_queue does not use the shared QID policy")
if "skb_get_effective_qos_priority(pkt->skb)" not in nft_flow:
    raise SystemExit("ERROR: nft flowtable does not use the shared priority policy")
for marker in ("if (skb->priority)", "skb_network_offset(skb)",
               "ipv4_get_dsfield(iph)", "ipv6_get_dsfield(ipv6h)",
               "rt_tos2priority"):
    if marker not in qos_header:
        raise SystemExit(f"ERROR: shared priority header lacks {marker}")
if "flow->priority = skb_get_effective_qos_priority(pkt->skb);" not in nft_flow:
    raise SystemExit("ERROR: nft flowtable does not capture priority from the first packet")
eval_body = function_body(nft_flow, "static void nft_flow_offload_eval(")
capture_pos = eval_body.find("flow->priority = skb_get_effective_qos_priority(pkt->skb);")
valid_pos = eval_body.find("flow->priority_valid = !!pkt->skb->priority;")
queue_pos = eval_body.find("flow_offload_add(flowtable, flow);")
if min(capture_pos, valid_pos, queue_pos) < 0 or not (capture_pos < valid_pos < queue_pos):
    raise SystemExit("ERROR: flow priority must be captured and marked valid before asynchronous offload is queued")
if "flow_rule->rule->priority = flow->priority;" not in flow_offload:
    raise SystemExit("ERROR: flow priority is not copied into directional flow rules")
if "flow_rule->rule->priority_valid = flow->priority_valid;" not in flow_offload:
    raise SystemExit("ERROR: flow priority validity is not copied into directional flow rules")
flow_alloc = function_body(flow_offload, "static int nf_flow_offload_alloc(")
if "FLOW_OFFLOAD_DIR_ORIGINAL" not in flow_alloc or "FLOW_OFFLOAD_DIR_REPLY" not in flow_alloc:
    raise SystemExit("ERROR: flow priority is not exported for both original and reply directions")
if "if (!rule->priority_valid)" not in ppe or "priority = rule->priority;" not in ppe:
    raise SystemExit("ERROR: PPE must reject DS-field-only flows and consume explicit priority")
if "FIELD_PREP(AIROHA_FOE_QID, priority)" not in ppe:
    raise SystemExit("ERROR: FOE QID is not derived from propagated priority")
if "priority = priority % AIROHA_NUM_QOS_QUEUES;" not in ppe:
    raise SystemExit("ERROR: PPE priority is not bounded to the eight hardware queues")
pon_cpu = function_body(eth, "static netdev_tx_t airoha_dev_xmit_common(")
pon_ppe = function_body(ppe, "static int airoha_ppe_foe_entry_prepare(")
for marker in ("channel = FIELD_GET(AIROHA_PON_QDMA_TCONT_MASK, pon_tag);",
               "nboq = channel;", "FIELD_PREP(QDMA_ETH_TXMSG_QUEUE_MASK",
               "qid % AIROHA_NUM_QOS_QUEUES"):
    if marker not in pon_cpu:
        raise SystemExit(f"ERROR: CPU PON bearer/QID contract missing {marker}")
for marker in ("channel = FIELD_GET(AIROHA_PON_QDMA_TCONT_MASK,",
               "FIELD_PREP(AIROHA_FOE_IB2_NBQ, channel)",
               "FIELD_GET(AIROHA_PON_QDMA_GEM_MASK, pon_tag)",
               "FIELD_PREP(AIROHA_FOE_IB2_DSCP, dsfield)",
               "FIELD_PREP(AIROHA_FOE_QID, priority)"):
    if marker not in pon_ppe:
        raise SystemExit(f"ERROR: PPE PON bearer/QID contract missing {marker}")
print("[OK] CPU/PPE priority extractors match; PON bearer channel/NBQ/GEM remain independent of QID")
start = npu.find("static int __airoha_npu_send_msg(")
if start < 0:
    raise SystemExit("ERROR: upstream 924 mailbox helper is not present")
end = npu.find("\n}\n", start)
if end < 0:
    raise SystemExit("ERROR: cannot delimit __airoha_npu_send_msg()")
body = npu[start:end]
ordered = [
    "memcpy(core->buf, data, len);",
    "dma_wmb();",
    "regmap_write(npu->regmap, REG_CR_MBQ0_CTRL(3) + offset, val);",
    "regmap_read(npu->regmap, REG_CR_MBQ0_CTRL(2) + offset, &val);",
    "regmap_write(npu->regmap, REG_CR_MBQ0_CTRL(2) + offset, val + 1);",
]
positions = [body.find(item) for item in ordered]
if any(pos < 0 for pos in positions) or positions != sorted(positions):
    raise SystemExit("ERROR: NPU mailbox payload/control/doorbell ordering is not correct")
reply_barrier = body.find("dma_rmb();")
reply_copy = body.find("memcpy(reply, core->buf")
if reply_barrier < 0 or reply_copy < 0 or reply_barrier > reply_copy:
    raise SystemExit("ERROR: NPU mailbox response copy is not protected by dma_rmb()")
if flow_ip.count("if (flow_table->type->family != NFPROTO_BRIDGE)") != 2:
    raise SystemExit("ERROR: expected both IPv4 TTL and IPv6 hop-limit bridge guards")
print("[OK] NPU mailbox ordering and both software bridge hop-limit guards verified")
PY
# GNU patch may leave .orig backups for successfully patched files. They are
# expected and do not indicate a failed hunk. Only .rej files are failures.
REJECTS="$(find "$KERNEL_DIR" -name '*.rej' -print)"
[ -z "$REJECTS" ] || { printf '%s\n' "$REJECTS"; die "Patch reject files remain in the prepared kernel tree"; }
echo "[OK] Pinned Linux 6.18 kernel patch series applied; AN7581 PON/PPE/NPU postconditions verified."
