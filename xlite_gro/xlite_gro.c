/*
 * xlite_gro: software GRO for SIM (rmnet_data0) traffic on the Netgear MR1100
 * (NTG9X50C_12.06.03.00, Linux 3.18.31, UP, PREEMPT).
 *
 * Design: G2 revision 2 with the owner decisions of G2-REVIEW-2 (xgro0,
 * attach only when enabled, first-packet scheduling without hrtimer, C1-C4)
 * and the probe_mergeable counter of G1-ADDENDUM-REVIEW.
 *
 * Packet path (all in NET_RX softirq, UP, so no locks are needed):
 *   rmnet_data0 rx_handler (xg_rx): IPv4/TCP (0x45, not a fragment) is moved
 *   to our queue with skb->dev = xgro0; the first queued packet schedules our
 *   NAPI, which net_rx_action polls in the same run (dev.c 4630 loop).
 *   xg_poll: napi_gro_receive() on xgro0 (NETIF_F_GRO, hard_header_len 0, so
 *   dev_gro_receive passes dev.c 4101 and gro_list_prepare compares 0 header
 *   bytes, 4026/4046); napi_complete() flushes.
 *   Every skb leaving GRO goes through netif_receive_skb_internal (dev.c
 *   3991, 4229) into __netif_receive_skb_core with dev = xgro0; the xgro0
 *   rx_handler (xg_restore) sets skb->dev = rmnet_data0 and returns
 *   RX_HANDLER_ANOTHER (dev.c 3800-3801); in the second round xg_rx sees the
 *   same skb in xg_restoring and passes it, so ip_rcv and netfilter get
 *   dev = rmnet_data0 (dev.c 3840).
 *
 * No module_exit (R2): napi_disable is not exported, so there is no safe
 * unload. `rmmod -f` (CONFIG_MODULE_FORCE_UNLOAD=y) must never be used.
 * RAM only (R14): the panel insmods it from /tmp and deletes the file.
 *
 * Revision 4: cloned/shared skb guard before GRO (rx_cloned, rx_shared,
 * unclone_fail); pskb_expand_head added to the R13 table.
 * Revision 5: no-benefit trip (min_ratio_x10, min_merge_pkts, trips_nomerge).
 * Revision 6: skb_unclone for every skb queued for GRO and only for those: a
 * passed packet is no longer copied (G5: after a trip every cloned packet was
 * still copied), and a probe_only packet queued behind a draining queue is now
 * uncloned too.
 * Revision 8: fast path (not diverting/probing: PASS before any work); NAPI
 *   weight 128, hold_pkts and poll_budget up to 128, a held batch fed in one poll;
 *   pshfix (clear PSH before GRO, TCP checksum fixed incrementally;
 *   counter psh_cleared); CPU time sums kept in u64 and exposed as us_unclone,
 *   us_gro, us_restore (units of 1.024 us): the 32-bit ns counters wrapped.
 * Revision 7.2: sort used-mask as two u32 words (the u64 shifts pulled in the
 *   libgcc helpers __aeabi_llsl/llsr, which G4 flagged as not in the R13 list).
 * Revision 7.1: flow-table hash fixed (jhash_3words, inline) so distinct flows get
 *   distinct slots; skb layout counters head_frag0/1, pay_linear/paged, truesize_sum.
 * Revision 10: merge while copying (parameter mg, default 0 = r9 behaviour).
 *   rmnet_map_deaggregate allocates one skb and copies the payload for every
 *   segment; then GRO builds a list of them and tcp splice copies every linear
 *   skb again (linear_to_page). With mg=1 a packet_type on the physical device
 *   sees each MAP buffer just before rmnet's rx_handler (dev.c delivers taps
 *   first), and copies in-order segments of one flow one after another into a
 *   page of that flow: one copy, one skb per run, contiguous pages, no second
 *   copy in splice. What it cannot merge goes through rmnet's own handler
 *   unchanged, in order. The original buffer is only read; it is emptied with
 *   __skb_pull, so rmnet finds nothing left and frees it.
 * Revision 10.1: run_due=1 gives every run its own deadline (with one timer for
 *   all, a run that starts late was cut short, so many flows merged badly).
 *   mg_any=1 (needs pshfix and hold_us): a short segment no longer ends a run.
 *   GRO needs equal sizes so that it can rebuild the very same packets; TCP does
 *   not: it is a byte stream, and what is sent on is cut into segments of the
 *   largest size seen, never larger than what came in.
 *   ackf=1: while downloading, consecutive pure ACKs that one LAN client sends
 *   for one connection within ackf_us are reduced to the newest one (it says
 *   everything the older ones said). Duplicate ACKs, SACK, window probes and
 *   anything that is not a plain advancing ACK are never held or dropped.
 * Revision 10.2: ackf 1 -> 0 no longer deadlocks. nf_unregister_hook() is called
 *   without rtnl: in 3.18.31 it ends in nf_queue_nf_hook_drop(), which takes
 *   rtnl_lock() itself (the QEMU guest hung there, G5 R10Q).
 * Revision 10.2kc: the check at load no longer asks for one build date and one set
 *   of addresses. It compares the code and the options this module depends on
 *   (xlite_gro_kcheck.h, the check of r9kc, unchanged), so one file serves every
 *   MR1100 firmware whose kernel has the same code. The packet path is unchanged.
 * Revision 7: P1 diagnostics (non-merge reasons, ip_summed mix, active flows,
 * rmnet batch, CPU ns via local_clock); P2 idfix (per-flow IP ID for atomic
 * TCP, RFC 6864 4.1); P3 hold-and-sort in our queue (hrtimer, hold_us/
 * hold_pkts, stable flow grouping); P4 poll_budget and poll_overrun_n.
 * All new behaviour is off by default (r6 behaviour); new R13 symbols:
 * local_clock, hrtimer_init, hrtimer_start, hrtimer_cancel.
 */
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/kernel.h>
#include <linux/slab.h>
#include <linux/netdevice.h>
#include <linux/skbuff.h>
#include <linux/ip.h>
#include <linux/tcp.h>
#include <linux/if_arp.h>
#include <linux/rtnetlink.h>
#include <linux/timer.h>
#include <linux/hrtimer.h>
#include <linux/jhash.h>
#include <linux/sched.h>
#include <net/checksum.h>
#include <linux/jiffies.h>
#include <linux/ktime.h>
#include <linux/kallsyms.h>
#include <linux/utsname.h>
#include <linux/bottom_half.h>
#include <net/net_namespace.h>
#include <net/ip.h>
#include <asm/unaligned.h>

/*
 * R13. Every real build defines XG_KC_FILE (Kbuild) and uses the kernel check;
 * the address table below is only left for the host harness.
 * Before: the device build used xlite_gro_fp.h (the G0-verified device kernel). The QEMU test build (G5 only) passes XG_FP=<file> to Kbuild, with a
 * table generated by gen_fp.py from the test kernel's System.map, so the
 * same fingerprint code runs in the tests.
 */
#ifndef XG_KC_FILE
#ifndef XG_FP_FILE
#define XG_FP_FILE "xlite_gro_fp.h"
#endif
#include XG_FP_FILE
#endif
#include <linux/mm.h>
#include <linux/gfp.h>
#include <net/tcp.h>
#include <linux/netfilter.h>
#include <linux/netfilter_ipv4.h>
#include <linux/time.h>

/*
 * The receive configuration of net/rmnet_data (rmnet_data_config.h and uapi/linux/rmnet_data.h, private to
 * that driver), read only. A copy, so that this file builds alone and in the test kernel; module.sh compares
 * its layout with the real header in every device build.
 */
/* XG_RMNET_BEGIN */
#define RMNET_DATA_MAX_LOGICAL_EP 256
#define RMNET_EPMODE_VND 1
#define RMNET_INGRESS_FIX_ETHERNET		(1 << 0)
#define RMNET_INGRESS_FORMAT_MAP		(1 << 1)
#define RMNET_INGRESS_FORMAT_DEAGGREGATION	(1 << 2)
#define RMNET_INGRESS_FORMAT_DEMUXING		(1 << 3)
#define RMNET_INGRESS_FORMAT_MAP_CKSUMV3	(1 << 5)
#define RMNET_INGRESS_FORMAT_MAP_CKSUMV4	(1 << 6)
struct rmnet_logical_ep_conf_s {
	uint8_t refcount;
	uint8_t rmnet_mode;
	uint8_t mux_id;
	struct timespec flush_time;
	struct net_device *egress_dev;
};
struct rmnet_phys_ep_conf_s {
	struct net_device *dev;
	struct rmnet_logical_ep_conf_s local_ep;
	struct rmnet_logical_ep_conf_s muxed_ep[RMNET_DATA_MAX_LOGICAL_EP];
	uint32_t ingress_data_format;
	uint32_t egress_data_format;
	uint16_t egress_agg_size;
	uint16_t egress_agg_count;
	uint8_t tail_spacing;
	/* uplink aggregation state follows: never touched here */
};
/* XG_RMNET_END */

/* vendor protocol number, in the device tree only; the value is the one rmnet_ingress_handler uses */
#ifndef ETH_P_MAP
#define ETH_P_MAP	0xDA1A
#endif

#define XG_NAPI_WEIGHT	128		/* r8: max poll_budget/hold batch; 3.18 prints a one-time weight notice */
#define XG_PROBE_SLOTS	64		/* probe_mergeable flow table (power of 2) */

/* ---- parameters (/sys/module/xlite_gro/parameters) ---------------------- */

static char *ifname = "rmnet_data0";
module_param(ifname, charp, 0444);
MODULE_PARM_DESC(ifname, "device to attach to (default rmnet_data0)");

static int probe_only;
module_param(probe_only, int, 0644);
MODULE_PARM_DESC(probe_only, "1: count only (rx_seen, probe_mergeable), never divert");

static int max_queue = 512;
module_param(max_queue, int, 0644);
MODULE_PARM_DESC(max_queue, "trip when more packets than this are queued");

static int max_poll_us = 5000;
module_param(max_poll_us, int, 0644);
MODULE_PARM_DESC(max_poll_us, "trip when one poll takes longer (microseconds)");

/* R5: no-benefit trip, checked once a second by the lease timer */
static int min_ratio_x10 = 20;
module_param(min_ratio_x10, int, 0644);
MODULE_PARM_DESC(min_ratio_x10, "trip when the merge ratio over the last second is below this / 10 (default 20 = 2.0)");
static int min_merge_pkts = 2000;
module_param(min_merge_pkts, int, 0644);
MODULE_PARM_DESC(min_merge_pkts, "packets diverted in one second before the merge ratio is judged");

/* r7 P2-P4 (all off / r6 behaviour by default) */
static int pshfix;
module_param(pshfix, int, 0644);
MODULE_PARM_DESC(pshfix, "1: clear TCP PSH (only if FIN/SYN/RST/URG are clear) on diverted skbs before GRO, TCP checksum fixed incrementally");
static int idfix;
module_param(idfix, int, 0644);
MODULE_PARM_DESC(idfix, "1: give atomic TCP (DF) a per-flow +1 IP ID before GRO (RFC 6864 4.1)");
static int hold_us;
module_param(hold_us, int, 0644);
MODULE_PARM_DESC(hold_us, "0: off; 1-500: hold our queue up to this long (or hold_pkts) and group it by flow");
static int hold_pkts = 32;
module_param(hold_pkts, int, 0644);
MODULE_PARM_DESC(hold_pkts, "with hold_us: schedule the poll once this many packets are queued");
static int poll_budget = 64;
module_param(poll_budget, int, 0644);
MODULE_PARM_DESC(poll_budget, "packets per poll (8-128); with hold_us the poll takes max(poll_budget, hold_pkts)");
static int poll_overrun_n = 1;
module_param(poll_overrun_n, int, 0644);
MODULE_PARM_DESC(poll_overrun_n, "trip after this many consecutive polls over max_poll_us (1 = r6)");

static int lease_ms = 15000;
module_param(lease_ms, int, 0644);
MODULE_PARM_DESC(lease_ms, "stop diverting if renew is not written within this time");

static int mg_any;
module_param(mg_any, int, 0644);
MODULE_PARM_DESC(mg_any, "with mg, pshfix and hold_us: 1: join in-order segments of any size");
static int run_due;
module_param(run_due, int, 0644);
MODULE_PARM_DESC(run_due, "with mg and hold_us: 0: all runs end together; 1: every run has its own deadline");
static int ackf_us = 1000;
module_param(ackf_us, int, 0644);
MODULE_PARM_DESC(ackf_us, "ackf: longest wait of an ACK (100-2000)");
static char *lanname = "bridge0";
module_param(lanname, charp, 0444);
MODULE_PARM_DESC(lanname, "device whose clients' ACKs are thinned");
static unsigned long af_seen, af_dropped, af_out, mg_polls;
module_param(af_seen, ulong, 0444);
module_param(af_dropped, ulong, 0444);
module_param(af_out, ulong, 0444);
module_param(mg_polls, ulong, 0444);

static char *physname = "rmnet_ipa0";
module_param(physname, charp, 0444);
MODULE_PARM_DESC(physname, "device that receives the MAP buffers");

/* counters (0444: read only from user space) */
static unsigned long mg_buffers, mg_frames, mg_bytes, mg_out, mg_fed, mg_unsup, mg_nomem, mg_badsum, mg_run_max;
module_param(mg_buffers, ulong, 0444);
module_param(mg_frames, ulong, 0444);
module_param(mg_bytes, ulong, 0444);
module_param(mg_out, ulong, 0444);
module_param(mg_fed, ulong, 0444);
module_param(mg_unsup, ulong, 0444);
module_param(mg_nomem, ulong, 0444);
module_param(mg_badsum, ulong, 0444);
module_param(mg_run_max, ulong, 0444);
static unsigned long rx_seen, rx_diverted, gro_delivered, trips, lease_expired;
static unsigned long attach_cnt, detach_cnt, attach_fail, dropped_detach, probe_mergeable, probe_eligible;
static unsigned long rx_cloned, rx_shared, unclone_fail;
static unsigned long trips_nomerge;
/* r7 P1 diagnostics (0444) */
static unsigned long miss_new, slot_collision, seq_gap_fwd, seq_back, id_jump, id_fixed;
static unsigned long no_df, ttl_tos_diff, doff_diff, psh_set;
static unsigned long sum_none, sum_unnecessary, sum_complete, sum_partial;
static unsigned long flows_max, batch_sum, batch_n, batch_max;
static unsigned long us_unclone, us_gro, us_restore, idfix_rewritten, poll_overruns, psh_cleared;
static u64 xg_ns_unclone, xg_ns_gro, xg_ns_restore;	/* r8: 64-bit sums; a 32-bit ulong of ns wrapped every 4.3 s */
#define XG_NS_ADD(acc, out, d) do { (acc) += (d); (out) = (unsigned long)((acc) >> 10); } while (0)
module_param(miss_new, ulong, 0444);
module_param(slot_collision, ulong, 0444);
module_param(seq_gap_fwd, ulong, 0444);
module_param(seq_back, ulong, 0444);
module_param(id_jump, ulong, 0444);
module_param(id_fixed, ulong, 0444);
module_param(no_df, ulong, 0444);
module_param(ttl_tos_diff, ulong, 0444);
module_param(doff_diff, ulong, 0444);
module_param(psh_set, ulong, 0444);
module_param(sum_none, ulong, 0444);
module_param(sum_unnecessary, ulong, 0444);
module_param(sum_complete, ulong, 0444);
module_param(sum_partial, ulong, 0444);
static unsigned long head_frag1, head_frag0, pay_linear, pay_paged, truesize_sum;
module_param(head_frag1, ulong, 0444);
module_param(head_frag0, ulong, 0444);
module_param(pay_linear, ulong, 0444);
module_param(pay_paged, ulong, 0444);
module_param(truesize_sum, ulong, 0444);
module_param(flows_max, ulong, 0444);
module_param(batch_sum, ulong, 0444);
module_param(batch_n, ulong, 0444);
module_param(batch_max, ulong, 0444);
module_param(us_unclone, ulong, 0444);	/* units of 1.024 us */
module_param(us_gro, ulong, 0444);
module_param(us_restore, ulong, 0444);
module_param(psh_cleared, ulong, 0444);
module_param(idfix_rewritten, ulong, 0444);
module_param(poll_overruns, ulong, 0444);
static unsigned long xg_last_div, xg_last_gro;	/* lease timer snapshots */
module_param(rx_seen, ulong, 0444);
module_param(rx_diverted, ulong, 0444);
module_param(gro_delivered, ulong, 0444);
module_param(trips, ulong, 0444);
module_param(lease_expired, ulong, 0444);
module_param_named(attach, attach_cnt, ulong, 0444);
module_param_named(detach, detach_cnt, ulong, 0444);
module_param(attach_fail, ulong, 0444);
module_param(dropped_detach, ulong, 0444);
module_param(probe_mergeable, ulong, 0444);
module_param(probe_eligible, ulong, 0444);
MODULE_PARM_DESC(probe_eligible, "probe_only: TCP segments with payload seen (denominator of probe_mergeable)");
module_param(trips_nomerge, ulong, 0444);
MODULE_PARM_DESC(trips_nomerge, "trips because merging did not pay off (also counted in trips)");
module_param(rx_cloned, ulong, 0444);
MODULE_PARM_DESC(rx_cloned, "eligible skbs that arrived cloned (shared data); real mode gives them a private head before GRO");
module_param(rx_shared, ulong, 0444);
MODULE_PARM_DESC(rx_shared, "eligible skbs with more than one user: never diverted");
module_param(unclone_fail, ulong, 0444);
MODULE_PARM_DESC(unclone_fail, "cloned skbs whose private copy could not be allocated: passed unmerged");

/* ---- state ---------------------------------------------------------------- */

static struct net_device *xg_dev;	/* xgro0, never unregistered */
static struct napi_struct *xg_napi;	/* kzalloc(sizeof + 256), spec section 4 */
static struct sk_buff_head xg_q;	/* touched only in softirq or under local_bh_disable */
static struct net_device *xg_attached;	/* rmnet_data0 while attached (held) */
static struct sk_buff *xg_restoring;	/* skb between xg_restore and its second round */
static int xg_want;			/* enabled written as 1 (process context, rtnl) */
static int xg_divert;			/* diverting now (cleared by trips and lease) */
static unsigned long xg_last_renew;	/* jiffies */
static struct timer_list xg_lease_timer;

struct xg_flow {			/* last packet of a flow (probe, P1 reasons, idfix) */
	__be32 saddr, daddr;
	__be32 ports;
	u32 next_seq;
	u32 sec;			/* xg_sec when last touched (active flows per second) */
	u16 id;				/* last original IP ID */
	u16 fixid;			/* idfix: last IP ID handed to GRO */
	u8 doff, ttl, tos;
	u8 valid;
};
static struct xg_flow xg_flows[XG_PROBE_SLOTS];
static u32 xg_sec = 1;
static unsigned long xg_flows_now;
static unsigned int xg_batch;		/* eligible rx_handler calls since the last poll */
static int xg_overrun_run;		/* consecutive polls over max_poll_us */
static int xg_hold_armed;		/* P3 hold timer pending */
static struct hrtimer xg_hold_timer;

/* r10: one run of in-order segments of a flow. NET_RX softirq or local_bh_disable only, like xg_q */
#define XG_PG_ORDER	3
#define XG_MAX_IP	65535U
struct xg_run {
	struct sk_buff *skb;		/* pending merged skb: headers linear, payload in frags; NULL: none */
	struct page *page;		/* page of this flow, kept between runs (one reference is ours) */
	unsigned int size, off;		/* its size in bytes and the next free byte */
	__be32 saddr, daddr, ports;
	u32 next_seq;
	unsigned int mss, segs;
	u32 used;			/* xg_sec of the last segment: idle pages are given back */
	u32 due;			/* run_due: deliver at this time (xg_now units) */
	u8 thlen;
};
static struct xg_run xg_runs[XG_PROBE_SLOTS];
static struct xg_run *xg_last;		/* run of the previous frame: usually the next one too */
static unsigned int xg_npend;		/* runs with a pending skb */

/* r10.1: pending ACKs of LAN clients */
#define XG_AF_SLOTS	32
#define XG_AF_MAX	16		/* one ACK stands for at most this many */
struct xg_ack {
	struct sk_buff *skb;		/* newest ACK of this connection, waiting; NULL: none */
	__be32 saddr, daddr, ports;	/* the connection, also while nothing waits */
	u32 ack;			/* its last ACK number and when it came */
	u32 at, gen;
	unsigned int n;
};
static struct xg_ack xg_acks[XG_AF_SLOTS];
static unsigned int xg_nack;		/* slots with a waiting ACK */
static u32 xg_af_gen;			/* changes when ACKs went by unseen: what a slot remembers is stale */
static int xg_af;			/* parameter ackf */
static int xg_af_on;			/* hook registered (rtnl) */
static struct sk_buff *xg_af_pass;	/* our own ACK on its second way through the hook */
static struct hrtimer xg_af_timer;
static int xg_af_armed, xg_af_due;
static int xg_mg;			/* parameter mg */
static int xg_mg_ok;			/* the last MAP buffer had a format we handle */
static struct net_device *xg_phys;	/* held while our packet_type is registered */
static rx_handler_func_t *xg_rmnet;	/* rmnet_rx_handler */
#define XG_KEY(s)	(*(u16 *)&(s)->cb[46])	/* flow slot, set before queueing, read before GRO */

/* ---- helpers --------------------------------------------------------------- */

static void xg_trip(const char *why)
{
	if (!xg_divert)
		return;
	xg_divert = 0;
	trips++;
	pr_warn_ratelimited("xlite_gro: trip (%s), diverting stopped\n", why);
	if (!skb_queue_empty(&xg_q) || xg_npend)
		napi_schedule(xg_napi);	/* r7: a held queue drains now (softirq context) */
}

/*
 * IPv4 TCP that GRO can merge: version 4 with ihl 5 (af_inet.c 1344 requires
 * 0x45), not a fragment. Anything else passes untouched (R10).
 */
static bool xg_eligible(struct sk_buff *skb)
{
	const struct iphdr *iph;

	if (skb->protocol != htons(ETH_P_IP))
		return false;
	if (!pskb_may_pull(skb, sizeof(struct iphdr)))
		return false;
	iph = (const struct iphdr *)skb->data;
	if (*(const u8 *)iph != 0x45 || iph->protocol != IPPROTO_TCP)
		return false;
	if (iph->frag_off & htons(IP_MF | IP_OFFSET))
		return false;
	return true;
}

/*
 * P1 (r7): classify every eligible TCP segment with payload against the
 * previous packet of its flow, with the 3.18 GRO rules (inet_gro_receive: IP
 * ID exactly +1, same TTL and TOS; tcp_gro_receive: contiguous sequence, same
 * header length). One reason per packet, the first rule that fails. O(1), no
 * allocation, the skb is not changed. Returns the flow slot (NULL: no payload
 * or headers not pullable).
 */
static struct xg_flow *xg_classify(struct sk_buff *skb)
{
	const struct iphdr *iph;
	const struct tcphdr *th;
	struct xg_flow *f;
	unsigned int thlen, plen;
	__be32 saddr, daddr, ports;
	u32 seq, h;
	u16 id;
	bool ok = true;

	if (!pskb_may_pull(skb, sizeof(struct iphdr) + sizeof(struct tcphdr)))
		return NULL;
	iph = (const struct iphdr *)skb->data;
	th = (const struct tcphdr *)(skb->data + sizeof(struct iphdr));
	thlen = th->doff * 4;
	if (thlen < sizeof(struct tcphdr) ||
	    (unsigned int)ntohs(iph->tot_len) < sizeof(struct iphdr) + thlen)
		return NULL;
	plen = (unsigned int)ntohs(iph->tot_len) - sizeof(struct iphdr) - thlen;
	if (!plen)
		return NULL;			/* pure ACK: nothing to merge */
	probe_eligible++;
	if (skb->head_frag) head_frag1++; else head_frag0++;
	if (skb->data_len) pay_paged++; else pay_linear++;
	truesize_sum += skb->truesize;
	switch (skb->ip_summed) {
	case CHECKSUM_NONE:		sum_none++; break;
	case CHECKSUM_UNNECESSARY:	sum_unnecessary++; break;
	case CHECKSUM_COMPLETE:		sum_complete++; break;
	default:			sum_partial++; break;
	}
	if (th->psh)
		psh_set++;
	/* skb->data may be only 2-byte aligned: 32-bit fields via get_unaligned */
	saddr = get_unaligned(&iph->saddr);
	daddr = get_unaligned(&iph->daddr);
	ports = get_unaligned((const __be32 *)&th->source);
	seq = ntohl(get_unaligned(&th->seq));
	id = ntohs(iph->id);
	/* r7.1: the r7 xor-fold kept only constant bits in the slot index, so
	 * flows differing only in port landed in one slot (flows_max=1). jhash is
	 * header-inline: no new kernel symbol. */
	h = jhash_3words((__force u32)saddr, (__force u32)daddr, (__force u32)ports, 0x58474f52);
	f = &xg_flows[h & (XG_PROBE_SLOTS - 1)];
	if (f->sec != xg_sec) {
		f->sec = xg_sec;
		xg_flows_now++;
	}
	if (!f->valid) {
		miss_new++;
		goto new_flow;
	}
	if (f->saddr != saddr || f->daddr != daddr || f->ports != ports) {
		slot_collision++;
		goto new_flow;
	}
	if (seq != f->next_seq) {
		if ((s32)(seq - f->next_seq) > 0)
			seq_gap_fwd++;
		else
			seq_back++;
		ok = false;
	} else if (!(iph->frag_off & htons(IP_DF))) {
		no_df++;
		ok = false;
	} else if (id == f->id) {
		id_fixed++;
		ok = false;
	} else if (id != (u16)(f->id + 1)) {
		id_jump++;
		ok = false;
	} else if (iph->ttl != f->ttl || iph->tos != f->tos) {
		ttl_tos_diff++;
		ok = false;
	} else if (th->doff != f->doff) {
		doff_diff++;
		ok = false;
	}
	if (ok)
		probe_mergeable++;
	f->fixid++;			/* idfix: next ID of this flow */
	goto update;
new_flow:
	f->saddr = saddr;
	f->daddr = daddr;
	f->ports = ports;
	f->fixid = id;			/* idfix: the first packet keeps its ID */
	f->valid = 1;
update:
	f->next_seq = seq + plen;
	f->id = id;
	f->doff = th->doff;
	f->ttl = iph->ttl;
	f->tos = iph->tos;
	return f;
}

/* ---- P3 hold timer (hardirq: only schedules our NAPI) ---------------------- */

static enum hrtimer_restart xg_hold_fn(struct hrtimer *t)
{
	(void)t;
	xg_hold_armed = 0;
	napi_schedule(xg_napi);
	return HRTIMER_NORESTART;
}

/*
 * Called with the queue length after queueing (softirq). Without hold (r6
 * behaviour) schedule on the 0->1 transition. With hold_us > 0 and diverting,
 * the first packet arms the hold timer and the poll is scheduled when the
 * timer fires or hold_pkts are queued (whichever first). A trip or lease expiry
 * schedules at once (xg_trip, xg_lease_fn).
 */
static void xg_kick(unsigned int n)
{
	int hus = hold_us, hp = hold_pkts;

	if (hus <= 0 || !xg_divert) {
		if (n == 1 || xg_hold_armed) {
			xg_hold_armed = 0;
			napi_schedule(xg_napi);
		}
		return;
	}
	if (hus > 10240)
		hus = 10240;
	if (hp < 2)
		hp = 2;
	if (hp > max_queue)
		hp = max_queue;
	if (hp > XG_NAPI_WEIGHT)
		hp = XG_NAPI_WEIGHT;
	if (n >= (unsigned int)hp) {
		xg_hold_armed = 0;	/* a late timer only schedules again: harmless */
		napi_schedule(xg_napi);
	} else if (n == 1 && !xg_hold_armed) {
		xg_hold_armed = 1;
		hrtimer_start(&xg_hold_timer, ns_to_ktime((u64)hus * 1000), HRTIMER_MODE_REL);
	}
}

/* ---- r10.1: time ------------------------------------------------------------- */

static u32 xg_now(void)			/* units of 1.024 us, wraps after 73 minutes: compare with (s32) */
{
	return (u32)(local_clock() >> 10);
}

static int xg_hold(void)
{
	int h = hold_us;

	return h > 10240 ? 10240 : h;
}

/* ---- r10: merge while copying ---------------------------------------------- */

static unsigned int xg_slot(__be32 saddr, __be32 daddr, __be32 ports)
{
	return jhash_3words((__force u32)saddr, (__force u32)daddr, (__force u32)ports, 0x58474f52) &
	       (XG_PROBE_SLOTS - 1);
}

/* How many packets of size mss carry len bytes (at most n; no division: it would be one more kernel symbol). */
static unsigned int xg_segs(unsigned int len, unsigned int mss, unsigned int n)
{
	unsigned int k = 1, sum = mss;

	while (sum < len && k < n) {
		sum += mss;
		k++;
	}
	return k;
}

/* Hand the pending skb of a run to the stack, as rmnet_data0 (the second round of xg_rx passes it). */
static void __xg_run_flush(struct xg_run *r, bool drop)
{
	struct sk_buff *skb = r->skb;
	struct iphdr *iph;
	struct tcphdr *th;

	if (!skb)
		return;
	r->skb = NULL;
	xg_npend--;
	if (drop || !xg_attached) {
		dropped_detach += r->segs;
		kfree_skb(skb);
		return;
	}
	if (r->segs > 1) {		/* what inet_gro_complete, tcp4_gro_complete and tcp_gro_complete do */
		iph = (struct iphdr *)skb->data;
		th = (struct tcphdr *)(skb->data + sizeof(struct iphdr));
		csum_replace2(&iph->check, iph->tot_len, htons(skb->len));
		iph->tot_len = htons(skb->len);
		th->check = ~csum_tcpudp_magic(iph->saddr, iph->daddr, skb->len - sizeof(struct iphdr), IPPROTO_TCP, 0);
		if (skb->data_len > r->mss) {	/* always, unless only short ones were joined */
			skb_shinfo(skb)->gso_size = r->mss;
			skb_shinfo(skb)->gso_segs = xg_segs(skb->data_len, r->mss, r->segs);
			skb_shinfo(skb)->gso_type = SKB_GSO_TCPV4;
		}
		skb->csum_start = (unsigned char *)th - skb->head;
		skb->csum_offset = offsetof(struct tcphdr, check);
		skb->ip_summed = CHECKSUM_PARTIAL;
	}
	if (r->segs > mg_run_max)
		mg_run_max = r->segs;
	mg_out++;
	gro_delivered++;
	xg_restoring = skb;
	netif_receive_skb(skb);
	xg_restoring = NULL;
}

static void xg_run_flush(struct xg_run *r)
{
	__xg_run_flush(r, false);
}

static void xg_runs_flush(bool drop)
{
	int i;

	for (i = 0; xg_npend && i < XG_PROBE_SLOTS; i++)
		__xg_run_flush(&xg_runs[i], drop);
}

/* Poll: deliver the runs whose time has come (all, unless run_due), and arm the timer for the rest. */
static void xg_runs_poll(void)
{
	int i, hus = xg_hold(), left;
	s32 next = 0x7fffffff, d;
	u32 now;

	if (!xg_npend)
		return;
	mg_polls++;
	if (!run_due || hus <= 0 || !xg_divert) {
		xg_runs_flush(false);
		return;
	}
	now = xg_now();
	left = xg_npend;
	for (i = 0; left && i < XG_PROBE_SLOTS; i++) {
		if (!xg_runs[i].skb)
			continue;
		left--;
		d = (s32)(xg_runs[i].due - now);
		/* a quarter of the hold early is fine: fewer polls. Far in the future: hold_us was lowered */
		if (d <= hus / 4 || d > hus)
			xg_run_flush(&xg_runs[i]);
		else if (d < next)
			next = d;
	}
	if (xg_npend) {
		xg_hold_armed = 1;
		hrtimer_start(&xg_hold_timer, ns_to_ktime((u64)next << 10), HRTIMER_MODE_REL);
	}
}

/* Give back the pages of runs that saw nothing for a second (all: every page). */
static void xg_runs_trim(bool all)
{
	int i;

	for (i = 0; i < XG_PROBE_SLOTS; i++) {
		struct xg_run *r = &xg_runs[i];

		if (r->page && !r->skb && (all || xg_sec - r->used > 1)) {
			put_page(r->page);
			r->page = NULL;
		}
	}
}

static bool xg_run_page(struct xg_run *r, unsigned int need)
{
	struct page *p;

	if (r->page) {
		if (r->size - r->off >= need)
			return true;
		put_page(r->page);
		r->page = NULL;
	}
	p = alloc_pages(GFP_ATOMIC | __GFP_COMP | __GFP_NOWARN | __GFP_NORETRY, XG_PG_ORDER);
	r->size = PAGE_SIZE << XG_PG_ORDER;
	if (!p) {
		p = alloc_page(GFP_ATOMIC | __GFP_NOWARN);
		r->size = PAGE_SIZE;
	}
	if (!p || r->size < need) {
		if (p)
			put_page(p);
		mg_nomem++;
		return false;
	}
	r->page = p;
	r->off = 0;
	return true;
}

/* rmnet_map_validate_ipv4_packet_checksum for TCP; true: the modem's checksum matches. */
static u16 xg_add16(u16 a, u16 b)
{
	u32 s = (u32)a + b;

	return (u16)(s + (s >> 16));
}

static bool xg_trailer_ok(const u8 *t, const struct iphdr *iph, const struct tcphdr *th)	/* IP header checksum verified before */
{
	u16 v, field = ntohs(th->check);

	v = (u16)~(((u16)t[6] << 8) | t[7]);	/* checksum over the whole IP packet; the IP header sums to 0xffff */
	v = xg_add16(v, 0);		/* minus the IP header, whose sum is 0xffff when its checksum is right */
	v = xg_add16(v, (u16)~ntohs((__force __be16)csum_tcpudp_magic(iph->saddr, iph->daddr,
			ntohs(iph->tot_len) - sizeof(struct iphdr), IPPROTO_TCP, 0)));
	v = (u16)~xg_add16(v, (u16)~field);
	if (!v && field == 0xffff)
		v = 0xffff;
	return v == field;
}

/*
 * One MAP frame: p = IP packet, len = its length without padding, trailer = the
 * modem's checksum trailer, or NULL if there is none or its valid bit is clear
 * (then the checksum is computed during the copy). Returns false when rmnet must take it.
 */
static bool xg_run_add(const u8 *p, unsigned int len, const u8 *trailer)
{
	u32 hdr[20];			/* IP (20) and TCP (up to 60), aligned */
	struct iphdr *iph = (struct iphdr *)hdr;
	struct tcphdr *th = (struct tcphdr *)&hdr[5];
	unsigned int thlen, hlen, plen, i;
	struct sk_buff *skb;
	struct xg_run *r;
	__be32 ports;
	__be32 w3;
	u32 seq;
	u8 *dst;
	u8 fl;
	bool end = false, any = mg_any && pshfix && hold_us > 0 && xg_divert;

	if (len < 41 || p[0] != 0x45 || p[9] != IPPROTO_TCP)
		return false;
	thlen = (p[32] >> 4) * 4;
	hlen = 20 + thlen;
	fl = p[33];
	/* data with only ACK, PSH, ECE; the rest (SYN, FIN, RST, URG, CWR) takes the old way */
	if (thlen < 20 || len <= hlen || (fl & ~0x48) != 0x10)
		return false;
	memcpy(hdr, p, hlen);
	if ((unsigned int)ntohs(iph->tot_len) != len || (iph->frag_off & htons(IP_MF | IP_OFFSET)) ||
	    ip_fast_csum((const u8 *)iph, 5))
		return false;
	plen = len - hlen;
	if (plen > PAGE_SIZE)
		return false;
	ports = hdr[5];
	seq = ntohl(th->seq);
	if (trailer && !xg_trailer_ok(trailer, iph, th))
		return false;

	r = xg_last;
	if (!r || r->ports != ports || r->saddr != iph->saddr || r->daddr != iph->daddr) {
		r = &xg_runs[xg_slot(iph->saddr, iph->daddr, ports)];
		xg_last = r;
	}
	skb = r->skb;
	if (skb) {
		const u32 *h = (const u32 *)skb->data;
		bool ok = r->saddr == iph->saddr && r->daddr == iph->daddr && r->ports == ports &&
			  r->next_seq == seq && r->thlen == thlen && (any || plen <= r->mss) &&
			  skb->len + plen <= XG_MAX_IP && (iph->frag_off & htons(IP_DF)) &&
			  !((h[0] ^ hdr[0]) & htonl(0xffff0000)) &&		/* version, ihl, tos */
			  !((h[1] ^ hdr[1]) & htonl(0x0000ffff)) &&		/* DF */
			  !((h[2] ^ hdr[2]) & htonl(0xff000000)) &&		/* ttl */
			  h[7] == hdr[7] && !((h[8] ^ hdr[8]) & ~htonl(0x00080000));	/* ack; flags but PSH, window */

		for (i = 10; ok && i < hlen / 4; i++)	/* TCP options */
			ok = h[i] == hdr[i];
		if (!ok) {
			xg_run_flush(r);
			skb = NULL;
		}
	}
	if (!xg_run_page(r, plen)) {
		xg_run_flush(r);	/* rmnet gets this one: keep the order */
		return false;
	}
	if (skb && skb_shinfo(skb)->nr_frags >= MAX_SKB_FRAGS &&
	    !skb_can_coalesce(skb, skb_shinfo(skb)->nr_frags, r->page, r->off)) {
		xg_run_flush(r);
		skb = NULL;
	}
	dst = (u8 *)page_address(r->page) + r->off;
	if (trailer) {
		memcpy(dst, p + hlen, plen);
	} else {			/* no hardware checksum: verify during the same copy */
		__wsum c = csum_partial_copy_nocheck(p + hlen, dst, plen, 0);

		c = csum_partial(th, thlen, c);
		if (csum_tcpudp_magic(iph->saddr, iph->daddr, len - 20, IPPROTO_TCP, c)) {
			mg_badsum++;
			xg_run_flush(r);
			return false;
		}
	}
	if (!skb) {
		skb = alloc_skb(128 + 80, GFP_ATOMIC);
		if (!skb) {
			mg_nomem++;
			return false;
		}
		skb_reserve(skb, 128);	/* room for the LAN headers of forwarded packets */
		memcpy(__skb_put(skb, hlen), hdr, hlen);
		skb->dev = xg_attached;
		skb->protocol = htons(ETH_P_IP);
		skb->ip_summed = CHECKSUM_UNNECESSARY;
		skb_reset_mac_header(skb);
		skb_reset_network_header(skb);
		skb_set_transport_header(skb, sizeof(struct iphdr));
		r->skb = skb;
		r->saddr = iph->saddr;
		r->daddr = iph->daddr;
		r->ports = ports;
		r->thlen = thlen;
		r->mss = plen;
		r->segs = 0;
		r->due = run_due && hold_us > 0 ? xg_now() + (u32)xg_hold() : 0;
		xg_npend++;
	}
	i = skb_shinfo(skb)->nr_frags;
	if (skb_can_coalesce(skb, i, r->page, r->off)) {
		skb_frag_size_add(&skb_shinfo(skb)->frags[i - 1], plen);
	} else {
		get_page(r->page);
		skb_fill_page_desc(skb, i, r->page, r->off, plen);
	}
	skb->len += plen;
	skb->data_len += plen;
	skb->truesize += plen + (plen >> 3);
	r->off += plen;
	if (plen > r->mss)
		r->mss = plen;		/* only with any: the first one was a short one */
	r->segs++;
	r->next_seq = seq + plen;
	r->used = xg_sec;
	w3 = hdr[8] & htonl(0x00080000);
	((u32 *)skb->data)[8] |= w3;	/* PSH of any segment stays on the last one */
	xg_attached->stats.rx_packets++;	/* rmnet_vnd_rx_fixup */
	xg_attached->stats.rx_bytes += len;
	rx_diverted++;
	mg_frames++;
	mg_bytes += plen;
	/* a short segment ends a run; PSH too, unless the panel asked to ignore it (download) */
	if (plen < r->mss && !any)
		end = true;
	if (end || skb->len + r->mss > XG_MAX_IP || (w3 && !pshfix))
		xg_run_flush(r);
	return true;
}

/* A frame we do not merge: a private copy goes through rmnet's own handler, as if it came alone. */
static bool xg_feed(struct sk_buff *skb, unsigned int flen)
{
	struct sk_buff *n = alloc_skb(flen + 64, GFP_ATOMIC);

	if (!n) {
		mg_nomem++;
		return false;
	}
	skb_reserve(n, 64);
	memcpy(__skb_put(n, flen), skb->data, flen);
	n->dev = skb->dev;
	n->protocol = skb->protocol;
	skb_reset_network_header(n);
	mg_fed++;
	if (xg_rmnet(&n) != RX_HANDLER_CONSUMED)
		kfree_skb(n);
	return true;
}

static void xg_mg_kick(void)
{
	int hus = xg_hold();

	if (!xg_npend)
		return;
	if (hus <= 0 || !xg_divert) {
		napi_schedule(xg_napi);
		return;
	}
	if (!xg_hold_armed) {
		xg_hold_armed = 1;
		hrtimer_start(&xg_hold_timer, ns_to_ktime((u64)hus * 1000), HRTIMER_MODE_REL);
	}
}

static void xg_mg_buffer(struct sk_buff *skb, struct net_device *dev)
{
	const struct rmnet_phys_ep_conf_s *cfg = rcu_dereference(dev->rx_handler_data);
	u32 need = RMNET_INGRESS_FORMAT_MAP | RMNET_INGRESS_FORMAT_DEAGGREGATION | RMNET_INGRESS_FORMAT_DEMUXING;
	unsigned int ck;

	if (!cfg || rcu_dereference(dev->rx_handler) != xg_rmnet || skb->data_len ||
	    (cfg->ingress_data_format & (need | RMNET_INGRESS_FIX_ETHERNET)) != need) {
		xg_mg_ok = 0;
		mg_unsup++;
		return;
	}
	if (!xg_mg_ok) {
		if (!skb_queue_empty(&xg_q))
			return;		/* packets still wait in the r9 queue: they go first */
		xg_mg_ok = 1;
	}
	ck = cfg->ingress_data_format & (RMNET_INGRESS_FORMAT_MAP_CKSUMV3 | RMNET_INGRESS_FORMAT_MAP_CKSUMV4) ? 8 : 0;
	mg_buffers++;
	while (skb->len > 4) {
		const u8 *p = skb->data;
		unsigned int plen = ((unsigned int)p[2] << 8) | p[3], flen = 4 + plen + ck;
		unsigned int tail = (p[0] & 0x3f) + cfg->tail_spacing;	/* padding */
		const struct rmnet_logical_ep_conf_s *ep = &cfg->muxed_ep[p[1]];

		if (!plen || flen > skb->len)
			break;		/* malformed: rmnet logs and drops the rest */
		if ((p[0] & 0x80) || !ep->refcount || ep->rmnet_mode != RMNET_EPMODE_VND ||
		    ep->egress_dev != xg_attached || tail >= plen ||
		    !xg_run_add(p + 4, plen - tail, ck && (p[4 + plen + 1] & 1) ? p + 4 + plen : NULL)) {
			if (!xg_feed(skb, flen))
				break;	/* no memory: rmnet takes this frame and the rest */
		}
		__skb_pull(skb, flen);
	}
	xg_mg_kick();
}

/* Tap on the physical device: runs before its rx_handler, on the same skb (one extra reference is ours). */
static int xg_mg_rcv(struct sk_buff *skb, struct net_device *dev, struct packet_type *pt, struct net_device *orig)
{
	(void)pt;
	(void)orig;
	if (skb->pkt_type != PACKET_OUTGOING && xg_mg && xg_divert && !probe_only && xg_attached &&
	    dev == xg_phys && skb->protocol == htons(ETH_P_MAP) && atomic_read(&skb->users) == 2)
		xg_mg_buffer(skb, dev);
	kfree_skb(skb);
	return 0;
}

/* true: "sent by us", so transmitted packets that still have a socket are not cloned for this tap */
static bool xg_mg_match(struct packet_type *pt, struct sock *sk)
{
	(void)pt;
	(void)sk;
	return true;
}

static struct packet_type xg_mg_pt = {
	.type = cpu_to_be16(ETH_P_ALL),
	.func = xg_mg_rcv,
	.id_match = xg_mg_match,
	.af_packet_priv = &xg_mg_pt,
};

static void xg_mg_attach(void)		/* rtnl */
{
	struct net_device *dev;

	ASSERT_RTNL();
	if (xg_phys || !xg_mg || !xg_attached)
		return;
	xg_rmnet = (rx_handler_func_t *)kallsyms_lookup_name("rmnet_rx_handler");
	dev = __dev_get_by_name(&init_net, physname);
	if (!xg_rmnet || !dev)
		return;
	dev_hold(dev);
	xg_phys = dev;
	xg_mg_pt.dev = dev;
	dev_add_pack(&xg_mg_pt);
}

static void xg_mg_detach(bool drop)		/* rtnl; drop: the devices are going away */
{
	struct net_device *dev = xg_phys;

	ASSERT_RTNL();
	if (!dev)
		return;
	dev_remove_pack(&xg_mg_pt);	/* waits in synchronize_net */
	local_bh_disable();
	xg_runs_flush(drop);
	xg_runs_trim(true);
	xg_mg_ok = 0;
	xg_phys = NULL;
	local_bh_enable();
	dev_put(dev);
}

/* A packet of rmnet_data0 that did not come from a run: the pending run of its flow goes first. */
static void xg_mg_order(struct sk_buff *skb)
{
	const struct iphdr *iph;
	struct xg_run *r;
	__be32 saddr, daddr, ports;

	if (!xg_npend || !pskb_may_pull(skb, sizeof(struct iphdr) + 4))
		return;
	iph = (const struct iphdr *)skb->data;
	saddr = get_unaligned(&iph->saddr);
	daddr = get_unaligned(&iph->daddr);
	ports = get_unaligned((const __be32 *)(skb->data + sizeof(struct iphdr)));
	r = &xg_runs[xg_slot(saddr, daddr, ports)];
	if (r->skb && r->saddr == saddr && r->daddr == daddr && r->ports == ports)
		xg_run_flush(r);
}

/* ---- r10.1: fewer ACKs from the LAN clients --------------------------------- */

/* Put a waiting ACK back on its way: again through ip_rcv and every hook, as if it arrived now. */
static void xg_ack_flush(struct xg_ack *a)
{
	struct sk_buff *skb = a->skb;

	if (!skb)
		return;
	a->skb = NULL;
	xg_nack--;
	af_out++;
	xg_af_pass = skb;
	netif_receive_skb(skb);
	xg_af_pass = NULL;
}

static void xg_acks_flush(void)
{
	int i;

	for (i = 0; xg_nack && i < XG_AF_SLOTS; i++)
		xg_ack_flush(&xg_acks[i]);
}

static enum hrtimer_restart xg_af_fn(struct hrtimer *t)
{
	(void)t;
	xg_af_armed = 0;
	xg_af_due = 1;
	napi_schedule(xg_napi);
	return HRTIMER_NORESTART;
}

/* TCP checksum of a pure ACK (hlen bytes, linear). */
static bool xg_ack_sum_ok(const struct sk_buff *skb, const struct iphdr *iph, const struct tcphdr *th, unsigned int hlen)
{
	if (skb->ip_summed == CHECKSUM_UNNECESSARY)
		return true;
	return !csum_tcpudp_magic(get_unaligned(&iph->saddr), get_unaligned(&iph->daddr), hlen, IPPROTO_TCP,
				  csum_partial(th, hlen, 0));
}

static unsigned int xg_af_hook(const struct nf_hook_ops *ops, struct sk_buff *skb, const struct net_device *in,
			       const struct net_device *out, int (*okfn)(struct sk_buff *))
{
	const struct iphdr *iph;
	const struct tcphdr *th;
	struct xg_ack *a;
	unsigned int hlen;
	__be32 ports;
	__be32 saddr, daddr;
	bool plain, same;
	u32 ack, now;
	int us;

	(void)ops;
	(void)out;
	(void)okfn;
	if (skb == xg_af_pass) {
		xg_af_pass = NULL;
		return NF_ACCEPT;
	}
	if (!xg_nack && (!xg_divert || hold_us <= 0 || !xg_mg_ok)) {
		xg_af_gen++;		/* only while downloading */
		return NF_ACCEPT;
	}
	if (!in || strcmp(in->name, lanname))
		return NF_ACCEPT;
	iph = (const struct iphdr *)skb_network_header(skb);
	if (*(const u8 *)iph != 0x45 || iph->protocol != IPPROTO_TCP || (iph->frag_off & htons(IP_MF | IP_OFFSET)) ||
	    !pskb_may_pull(skb, sizeof(struct iphdr) + sizeof(struct tcphdr)))
		return NF_ACCEPT;
	iph = (const struct iphdr *)skb_network_header(skb);
	th = (const struct tcphdr *)((const u8 *)iph + sizeof(struct iphdr));
	ports = get_unaligned((const __be32 *)th);
	ack = ntohl(get_unaligned(&th->ack_seq));
	saddr = get_unaligned(&iph->saddr);
	daddr = get_unaligned(&iph->daddr);
	a = &xg_acks[jhash_3words((__force u32)saddr, (__force u32)daddr, (__force u32)ports, 0x41434b31) &
		     (XG_AF_SLOTS - 1)];
	same = a->saddr == saddr && a->daddr == daddr && a->ports == ports;
	hlen = th->doff * 4;
	/* only ACK set, no data, no options (or only a timestamp: 12 bytes, NOP NOP TS) */
	plain = ((const u8 *)th)[13] == 0x10 && ntohs(iph->tot_len) == sizeof(struct iphdr) + hlen &&
		skb->ip_summed != CHECKSUM_PARTIAL && !skb_shared(skb);
	if (plain && hlen != sizeof(struct tcphdr))
		plain = hlen == sizeof(struct tcphdr) + 12 && pskb_may_pull(skb, sizeof(struct iphdr) + hlen) &&
			get_unaligned((const __be32 *)(skb_network_header(skb) + 40)) == htonl(0x0101080a);
	iph = (const struct iphdr *)skb_network_header(skb);
	th = (const struct tcphdr *)((const u8 *)iph + sizeof(struct iphdr));

	/* never hold or drop a damaged one: TCP must see and count it */
	if (plain)
		plain = xg_ack_sum_ok(skb, iph, th, hlen);

	if (a->skb) {
		if (same && plain && (s32)(ack - a->ack) > 0 && a->n < XG_AF_MAX && xg_divert) {
			kfree_skb(a->skb);	/* the new one says more: it takes the place */
			a->skb = skb;
			a->ack = ack;
			a->n++;
			af_seen++;
			af_dropped++;
			return NF_STOLEN;
		}
		xg_ack_flush(a);	/* other connection, duplicate ACK, data...: keep the order */
	}
	now = xg_now();
	/* hold only in a stream of advancing ACKs: the previous one came less than 2 ms ago */
	if (!same || a->gen != xg_af_gen || !plain || (s32)(ack - a->ack) <= 0 || now - a->at > 2000 || !xg_divert || hold_us <= 0 || !xg_mg_ok) {
		a->saddr = saddr;
		a->daddr = daddr;
		a->ports = ports;
		a->ack = ack;
		a->gen = xg_af_gen;
		a->at = plain ? now : now - 100000;	/* anything special: the next one is not held */
		return NF_ACCEPT;
	}
	a->skb = skb;
	a->ack = ack;
	a->at = now;
	a->n = 1;
	xg_nack++;
	af_seen++;
	if (!xg_af_armed) {
		us = ackf_us;
		if (us < 100)
			us = 100;
		if (us > 2000)
			us = 2000;
		xg_af_armed = 1;
		hrtimer_start(&xg_af_timer, ns_to_ktime((u64)us * 1000), HRTIMER_MODE_REL);
	}
	return NF_STOLEN;
}

/* ---- rx_handler on rmnet_data0 -------------------------------------------- */

static rx_handler_result_t xg_rx(struct sk_buff **pskb)
{
	struct sk_buff *skb = *pskb;
	struct xg_flow *f;
	unsigned int qlen;

	if (skb == xg_restoring) {	/* our own skb, second round after xg_restore */
		xg_restoring = NULL;
		return RX_HANDLER_PASS;
	}
	rx_seen++;
	/* r8 fast path: not diverting, not probing, nothing queued -> untouched, no diagnostics */
	if (!xg_divert && !probe_only && skb_queue_empty(&xg_q) && !xg_npend)
		return RX_HANDLER_PASS;
	if (!xg_eligible(skb))
		return RX_HANDLER_PASS;
	if (xg_npend)
		xg_mg_order(skb);
	if (xg_mg_ok && skb_queue_empty(&xg_q))
		return RX_HANDLER_PASS;	/* r10: what rmnet still delivers itself is not worth queueing */
	/*
	 * R4: GRO must never see a cloned or shared skb. It rewrites skb_shared_info
	 * (frags, gso fields), which clones share, so merging one corrupts the other
	 * copy: the crash seen with `ethtool -K rmnet_data0 gro on` on this kernel.
	 * Shared (users > 1): someone else holds this exact skb, never touch it.
	 * Cloned: counted here; given a private head below only if it is queued (r6).
	 */
	if (unlikely(skb_shared(skb))) {
		rx_shared++;
		return RX_HANDLER_PASS;
	}
	if (unlikely(skb_cloned(skb)))
		rx_cloned++;
	f = xg_classify(skb);		/* P1: always counted, probe and real */
	xg_batch++;
	if (probe_only) {
		if (skb_queue_empty(&xg_q))
			return RX_HANDLER_PASS;
		/* queue still draining from an earlier real-mode period: keep order */
	} else if (!xg_divert && skb_queue_empty(&xg_q)) {
		return RX_HANDLER_PASS;
	}
	/* r6: every skb queued for GRO gets a private head, in any mode; a passed one is untouched */
	if (unlikely(skb_cloned(skb))) {
		u64 t0 = local_clock();
		int err = skb_unclone(skb, GFP_ATOMIC);

		XG_NS_ADD(xg_ns_unclone, us_unclone, local_clock() - t0);
		if (err) {
			unclone_fail++;
			return RX_HANDLER_PASS;
		}
	}
	/*
	 * P2 idfix: atomic datagrams only (DF=1, MF=0, offset 0; ihl=5 by
	 * xg_eligible). RFC 6864 4.1: their IP ID carries no meaning. The header
	 * is private here (not cloned). csum_replace2 keeps the IP header sum, so
	 * the IP checksum stays valid and a CHECKSUM_COMPLETE skb->csum stays
	 * right. The TCP checksum does not cover the IP ID and is not touched.
	 */
	if (idfix && f && !probe_only) {
		struct iphdr *iph = (struct iphdr *)skb->data;
		__be16 nid = htons(f->fixid);

		if ((iph->frag_off & htons(IP_DF | IP_MF | IP_OFFSET)) == htons(IP_DF) && iph->id != nid) {
			csum_replace2(&iph->check, iph->id, nid);
			iph->id = nid;
			idfix_rewritten++;
		}
	}
	/*
	 * r8 pshfix: tcp_gro_receive (3.18) flushes the merged skb at every PSH;
	 * on the device 49% of segments carry PSH, which capped the ratio at ~2.
	 * Only data segments with PSH and none of FIN/SYN/RST/URG; no other flag
	 * is touched. The TCP checksum is fixed incrementally (csum_replace2 on
	 * the 16-bit flag word): for CHECKSUM_NONE GRO then validates the whole
	 * sum in software, for UNNECESSARY nothing re-checks it. CHECKSUM_COMPLETE
	 * and PARTIAL are left alone (skb->csum would need fixing too).
	 */
	if (pshfix && !probe_only &&
	    (skb->ip_summed == CHECKSUM_NONE || skb->ip_summed == CHECKSUM_UNNECESSARY)) {
		struct iphdr *iph = (struct iphdr *)skb->data;
		__be16 *fw = (__be16 *)((u8 *)iph + iph->ihl * 4 + 12);
		__be16 o = *fw;

		if ((o & htons(0x0008)) && !(o & htons(0x0027))) {
			__be16 n = o & ~htons(0x0008);
			struct tcphdr *th = (struct tcphdr *)((u8 *)iph + iph->ihl * 4);

			csum_replace2(&th->check, o, n);
			*fw = n;
			psh_cleared++;
		}
	}
	qlen = skb_queue_len(&xg_q);
	if (qlen >= (unsigned int)max_queue) {
		xg_trip("max_queue");
		if (qlen >= 2 * (unsigned int)max_queue)
			return RX_HANDLER_PASS;	/* hard bound on memory */
	}
	XG_KEY(skb) = f ? (u16)(f - xg_flows) : XG_PROBE_SLOTS;
	skb->dev = xg_dev;
	__skb_queue_tail(&xg_q, skb);
	rx_diverted++;
	xg_kick(qlen + 1);		/* NET_RX softirq: R7 holds */
	return RX_HANDLER_CONSUMED;
}

/* ---- rx_handler on xgro0: give the packet back to rmnet_data0 ------------- */

static rx_handler_result_t xg_restore(struct sk_buff **pskb)
{
	struct sk_buff *skb = *pskb;
	struct net_device *dev = xg_attached;
	u64 t0 = local_clock();

	if (!dev) {			/* detached: never point at a departing device */
		dropped_detach++;
		kfree_skb(skb);
		XG_NS_ADD(xg_ns_restore, us_restore, local_clock() - t0);
		return RX_HANDLER_CONSUMED;
	}
	skb->dev = dev;
	gro_delivered++;
	xg_restoring = skb;
	XG_NS_ADD(xg_ns_restore, us_restore, local_clock() - t0);
	return RX_HANDLER_ANOTHER;
}

/* ---- NAPI poll -------------------------------------------------------------- */

static struct sk_buff *xg_in[XG_NAPI_WEIGHT], *xg_out[XG_NAPI_WEIGHT];	/* NET_RX only, UP */

static int xg_poll(struct napi_struct *napi, int budget)
{
	struct sk_buff *skb, **v = xg_in;
	u64 t0 = local_clock(), dt;
	int lim = poll_budget, n = 0, i, j, m;
	int ovn = poll_overrun_n < 1 ? 1 : poll_overrun_n;

	if (xg_batch) {			/* P1: rmnet batch between our polls */
		batch_sum += xg_batch;
		batch_n++;
		if (xg_batch > batch_max)
			batch_max = xg_batch;
		xg_batch = 0;
	}
	if (hold_us > 0 && hold_pkts > lim)
		lim = hold_pkts;	/* r8: the whole held batch in one poll (3.18 flushes gro_list every round) */
	if (lim < 8)
		lim = 8;
	if (lim > budget)
		lim = budget;
	if (lim > XG_NAPI_WEIGHT)
		lim = XG_NAPI_WEIGHT;
	while (n < lim && (skb = __skb_dequeue(&xg_q)) != NULL)
		xg_in[n++] = skb;
	if (hold_us > 0 && n > 2) {
		/* P3: group by flow, stable (arrival order kept inside a flow), O(n^2), n <= 128 */
		u32 used[4];	/* 32-bit words: no 64-bit shift helpers; zeroed by hand, an initializer became memset (G4) */

		used[0] = 0; used[1] = 0; used[2] = 0; used[3] = 0;

		for (i = 0, m = 0; i < n; i++) {
			if (used[i >> 5] & (1U << (i & 31)))
				continue;
			for (j = i; j < n; j++) {
				if (!(used[j >> 5] & (1U << (j & 31))) && XG_KEY(xg_in[j]) == XG_KEY(xg_in[i])) {
					xg_out[m++] = xg_in[j];
					used[j >> 5] |= 1U << (j & 31);
				}
			}
		}
		v = xg_out;
	}
	for (i = 0; i < n; i++)
		napi_gro_receive(napi, v[i]);
	xg_runs_poll();
	if (xg_af_due) {
		xg_af_due = 0;
		xg_acks_flush();
	}
	if (n < budget) {
		napi_complete(napi);	/* flushes GRO; delivery goes through xg_restore */
		/*
		 * xg_rx schedules only on the 0->1 queue transition (or on hold): if
		 * anything is still queued, schedule again so the queue can never be
		 * left with no NAPI pending (F1). NET_RX softirq context: R7 holds.
		 */
		if (!skb_queue_empty(&xg_q))
			napi_schedule(napi);
	}
	dt = local_clock() - t0;
	XG_NS_ADD(xg_ns_gro, us_gro, dt);			/* napi_gro_receive + flush, includes stack delivery */
	if (dt > (u64)max_poll_us * 1000) {
		poll_overruns++;
		if (++xg_overrun_run >= ovn) {
			xg_overrun_run = 0;
			xg_trip("max_poll_us");
		}
	} else {
		xg_overrun_run = 0;
	}
	return n;
}

/* ---- attach / detach (process context, rtnl held) ------------------------- */

static int xg_attach(struct net_device *dev)
{
	int err;

	ASSERT_RTNL();
	if (xg_attached || dev == xg_dev || !net_eq(dev_net(dev), &init_net))
		return 0;
	dev_hold(dev);
	err = netdev_rx_handler_register(dev, xg_rx, NULL);
	if (err) {
		dev_put(dev);
		attach_fail++;
		pr_warn("xlite_gro: cannot attach to %s (%d)\n", dev->name, err);
		return err;
	}
	local_bh_disable();
	xg_attached = dev;
	xg_divert = xg_want;
	local_bh_enable();
	attach_cnt++;
	xg_mg_attach();
	return 0;
}

static void xg_detach(void)
{
	struct net_device *dev = xg_attached;
	struct sk_buff *skb;

	ASSERT_RTNL();
	if (!dev)
		return;
	xg_divert = 0;
	xg_mg_detach(true);
	netdev_rx_handler_unregister(dev);	/* waits in synchronize_net */
	hrtimer_cancel(&xg_hold_timer);	/* r7: no late poll schedule for a departing device */
	xg_hold_armed = 0;
	local_bh_disable();
	xg_attached = NULL;
	xg_restoring = NULL;
	while ((skb = __skb_dequeue(&xg_q)) != NULL) {
		dropped_detach++;
		kfree_skb(skb);
	}
	napi_gro_flush(xg_napi, false);	/* held skbs reach xg_restore and are dropped */
	local_bh_enable();
	synchronize_net();
	dev_put(dev);
	detach_cnt++;
}

#define XG_DRAIN_PASSES	32

/*
 * Deliver what is queued before an explicit disable, order kept. One pass runs
 * NET_RX once (local_bh_enable), which polls at most XG_NAPI_WEIGHT packets;
 * up to XG_DRAIN_PASSES passes, so no loss up to 32 x 64 queued packets (more
 * than the 2 x max_queue hard bound at the default). Whatever is still queued
 * after that is dropped by xg_detach and counted in dropped_detach (F2).
 */
static void xg_drain(void)
{
	int pass;

	for (pass = 0; pass < XG_DRAIN_PASSES; pass++) {
		local_bh_disable();
		if (skb_queue_empty(&xg_q) && !xg_npend) {
			local_bh_enable();
			return;
		}
		napi_schedule(xg_napi);
		local_bh_enable();	/* runs NET_RX now: R7 */
	}
}

/* ---- lease (TIMER softirq) ------------------------------------------------- */

static void xg_lease_fn(unsigned long data)
{
	(void)data;
	if (!xg_want)
		return;
	if (xg_flows_now > flows_max)	/* P1: distinct active flows in the last second */
		flows_max = xg_flows_now;
	xg_flows_now = 0;
	xg_sec++;
	xg_runs_trim(false);
	/*
	 * R5 no-benefit trip: if the last second diverted enough packets but GRO
	 * merged them less than min_ratio_x10/10 on average, the module only adds
	 * per-packet cost (unclone, an extra receive pass). Under that load on the
	 * single core it starved user space in G5 test 4. Stop diverting; the queue
	 * drains in order as for any trip.
	 */
	if (xg_divert) {
		unsigned long d = rx_diverted - xg_last_div, g = gro_delivered - xg_last_gro;

		if (d >= (unsigned long)min_merge_pkts && d * 10 < g * (unsigned long)min_ratio_x10) {
			trips_nomerge++;
			xg_trip("no_merge");
		}
	}
	xg_last_div = rx_diverted;
	xg_last_gro = gro_delivered;
	if (xg_divert && time_after(jiffies, xg_last_renew + msecs_to_jiffies(lease_ms))) {
		xg_divert = 0;
		lease_expired++;
		pr_warn_ratelimited("xlite_gro: lease expired, diverting stopped\n");
		if (!skb_queue_empty(&xg_q) || xg_npend)
			napi_schedule(xg_napi);	/* softirq context: runs in this __do_softirq */
	}
	mod_timer(&xg_lease_timer, jiffies + HZ);
}

/* ---- sysfs: enabled, renew -------------------------------------------------- */

static int xg_enabled_set(const char *val, const struct kernel_param *kp)
{
	struct net_device *dev;
	int v, err;

	(void)kp;
	if (!xg_napi)
		return -EAGAIN;		/* not at insmod time: init has not run yet */
	err = kstrtoint(val, 0, &v);
	if (err)
		return err;
	if (v != 0 && v != 1)
		return -EINVAL;
	rtnl_lock();
	if (v) {
		xg_last_renew = jiffies;
		xg_want = 1;
		local_bh_disable();	/* R5: the no-benefit window starts now, not at an older tick */
		xg_last_div = rx_diverted;
		xg_last_gro = gro_delivered;
		local_bh_enable();
		mod_timer(&xg_lease_timer, jiffies + HZ);
		if (xg_attached) {
			local_bh_disable();
			xg_divert = 1;		/* re-enable after a trip or lease expiry */
			local_bh_enable();
		} else {
			dev = __dev_get_by_name(&init_net, ifname);
			if (dev)
				xg_attach(dev);	/* else: the notifier attaches it later */
		}
	} else {
		xg_want = 0;
		xg_divert = 0;
		xg_drain();
		xg_detach();
		del_timer(&xg_lease_timer);
	}
	rtnl_unlock();
	return 0;
}

static int xg_enabled_get(char *buf, const struct kernel_param *kp)
{
	(void)kp;
	return scnprintf(buf, PAGE_SIZE, "%d\n", xg_divert);
}

static const struct kernel_param_ops xg_enabled_ops = {
	.set = xg_enabled_set,
	.get = xg_enabled_get,
};
module_param_cb(enabled, &xg_enabled_ops, NULL, 0644);
MODULE_PARM_DESC(enabled, "1: attach and divert; 0: drain and detach (default 0)");

static struct nf_hook_ops xg_af_ops = {
	.hook = xg_af_hook,
	.owner = THIS_MODULE,
	.pf = NFPROTO_IPV4,
	.hooknum = NF_INET_PRE_ROUTING,
	.priority = INT_MIN,
};

static int xg_af_set(const char *val, const struct kernel_param *kp)
{
	int v, err = kstrtoint(val, 0, &v);

	(void)kp;
	if (err)
		return err;
	if (!xg_napi)
		return -EAGAIN;
	if (v != 0 && v != 1)
		return -EINVAL;
	/* parameter writes are serialized by the kernel's param lock */
	if (v && !xg_af_on) {
		rtnl_lock();
		xg_af_gen++;
		err = nf_register_hook(&xg_af_ops);
		xg_af_on = !err;
		xg_af = xg_af_on;
		rtnl_unlock();
	} else if (!v && xg_af_on) {
		/*
		 * Not under rtnl: in 3.18.31 nf_unregister_hook() ends in nf_queue_nf_hook_drop(),
		 * which takes rtnl_lock() (r10.1 hung here). It waits in synchronize_net, so no
		 * hook call is running afterwards; the ACKs it left are flushed under rtnl, like
		 * the netdevice notifier that frees them when the LAN device goes away.
		 */
		nf_unregister_hook(&xg_af_ops);
		rtnl_lock();
		xg_af_on = 0;
		xg_af = 0;
		local_bh_disable();
		xg_acks_flush();
		local_bh_enable();
		rtnl_unlock();
	}
	return err;
}

static int xg_af_get(char *buf, const struct kernel_param *kp)
{
	(void)kp;
	return scnprintf(buf, PAGE_SIZE, "%d\n", xg_af);
}

static const struct kernel_param_ops xg_af_param_ops = {
	.set = xg_af_set,
	.get = xg_af_get,
};
module_param_cb(ackf, &xg_af_param_ops, NULL, 0644);
MODULE_PARM_DESC(ackf, "1: thin the ACKs of LAN clients while downloading with mg; 0: off (default)");

static int xg_mg_set(const char *val, const struct kernel_param *kp)
{
	int v, err = kstrtoint(val, 0, &v);

	(void)kp;
	if (err)
		return err;
	if (!xg_napi)
		return -EAGAIN;
	if (v != 0 && v != 1)
		return -EINVAL;
	rtnl_lock();
	xg_mg = v;
	if (v)
		xg_mg_attach();
	else
		xg_mg_detach(false);
	rtnl_unlock();
	return 0;
}

static int xg_mg_get(char *buf, const struct kernel_param *kp)
{
	(void)kp;
	return scnprintf(buf, PAGE_SIZE, "%d\n", xg_mg ? (xg_mg_ok ? 1 : 2) : 0);	/* 2: asked for, not active yet */
}

static const struct kernel_param_ops xg_mg_ops = {
	.set = xg_mg_set,
	.get = xg_mg_get,
};
module_param_cb(mg, &xg_mg_ops, NULL, 0644);
MODULE_PARM_DESC(mg, "1: merge while copying (r10); 0: r9 behaviour (default)");

static int xg_renew_set(const char *val, const struct kernel_param *kp)
{
	(void)val;
	(void)kp;
	xg_last_renew = jiffies;
	return 0;
}

static int xg_renew_get(char *buf, const struct kernel_param *kp)
{
	(void)kp;
	return scnprintf(buf, PAGE_SIZE, "%u\n", jiffies_to_msecs(jiffies - xg_last_renew));
}

static const struct kernel_param_ops xg_renew_ops = {
	.set = xg_renew_set,
	.get = xg_renew_get,
};
module_param_cb(renew, &xg_renew_ops, NULL, 0644);
MODULE_PARM_DESC(renew, "write anything to renew the lease; read: ms since last renew");

/* ---- netdevice notifier (rtnl held) ------------------------------------------ */

static int xg_netdev_event(struct notifier_block *nb, unsigned long event, void *ptr)
{
	struct net_device *dev = netdev_notifier_info_to_dev(ptr);

	(void)nb;
	if ((event == NETDEV_GOING_DOWN || event == NETDEV_UNREGISTER) && !strcmp(dev->name, lanname)) {
		int i;

		local_bh_disable();	/* a waiting ACK points at this device */
		for (i = 0; xg_nack && i < XG_AF_SLOTS; i++) {
			if (!xg_acks[i].skb)
				continue;
			kfree_skb(xg_acks[i].skb);
			xg_acks[i].skb = NULL;
			xg_nack--;
		}
		local_bh_enable();
	}
	switch (event) {
	case NETDEV_REGISTER:
	case NETDEV_CHANGENAME:
		if (dev == xg_attached) {
			if (strcmp(dev->name, ifname))
				xg_detach();	/* renamed away */
		} else if (xg_want && !xg_attached && !strcmp(dev->name, ifname)) {
			xg_attach(dev);
		} else if (!strcmp(dev->name, physname)) {
			xg_mg_attach();
		}
		break;
	case NETDEV_UNREGISTER:
		if (dev == xg_phys)
			xg_mg_detach(false);
		if (dev == xg_attached)
			xg_detach();
		break;
	}
	return NOTIFY_DONE;
}

static struct notifier_block xg_nb = {
	.notifier_call = xg_netdev_event,
};

/* ---- xgro0 ------------------------------------------------------------------- */

static netdev_tx_t xg_xmit(struct sk_buff *skb, struct net_device *dev)
{
	(void)dev;
	kfree_skb(skb);			/* never up, never routed: nothing is sent */
	return NETDEV_TX_OK;
}

static const struct net_device_ops xg_ops = {
	.ndo_start_xmit = xg_xmit,
};

static void xg_setup(struct net_device *dev)
{
	dev->netdev_ops = &xg_ops;
	dev->type = ARPHRD_NONE;
	dev->hard_header_len = 0;	/* gro_list_prepare compares 0 header bytes */
	dev->addr_len = 0;
	dev->mtu = 65535;
	dev->flags = IFF_NOARP;
	dev->tx_queue_len = 0;
	dev->features = NETIF_F_GRO;
	dev->hw_features = 0;
}

/* ---- R13 fingerprint ----------------------------------------------------------- */

#ifdef XG_KC_FILE
#include "xlite_gro_kcheck.h"
#define xg_fingerprint xg_kernel_check
#else
static int xg_fingerprint(void)
{
	unsigned long a;

	if (strcmp(init_uts_ns.name.release, XG_FP_RELEASE) ||
	    strcmp(init_uts_ns.name.version, XG_FP_VERSION)) {
		pr_err("xlite_gro: kernel %s %s is not NTG9X50C_12.06.03.00, refusing\n",
		       init_uts_ns.name.release, init_uts_ns.name.version);
		return -ENOEXEC;
	}
#define XG_CHECK_EXPORTED(sym, addr)						\
	if ((unsigned long)&sym != (addr)) {					\
		pr_err("xlite_gro: %s at %08lx, expected %08lx, refusing\n",	\
		       #sym, (unsigned long)&sym, (unsigned long)(addr));	\
		return -ENOEXEC;						\
	}
	XG_FP_EXPORTED(XG_CHECK_EXPORTED)
#undef XG_CHECK_EXPORTED
#define XG_CHECK_STATIC(name, addr)						\
	a = kallsyms_lookup_name(name);						\
	if (a != (addr)) {							\
		pr_err("xlite_gro: %s at %08lx, expected %08lx, refusing\n",	\
		       name, a, (unsigned long)(addr));				\
		return -ENOEXEC;						\
	}
	XG_FP_STATIC(XG_CHECK_STATIC)
#undef XG_CHECK_STATIC
	return 0;
}
#endif

/* ---- init (no exit, R2) ---------------------------------------------------------- */

static int __init xg_init(void)
{
	int err;

	err = xg_fingerprint();
	if (err)
		return err;
	if (max_queue < 16 || max_queue > 4096 || max_poll_us < 100 || lease_ms < 1000 ||
	    min_ratio_x10 < 10 || min_ratio_x10 > 100 || min_merge_pkts < 100 ||
	    idfix < 0 || idfix > 1 || pshfix < 0 || pshfix > 1 || hold_us < 0 || hold_us > 500 || hold_pkts < 2 || hold_pkts > XG_NAPI_WEIGHT ||
	    poll_budget < 8 || poll_budget > XG_NAPI_WEIGHT || poll_overrun_n < 1 || poll_overrun_n > 100)
		return -EINVAL;

	__skb_queue_head_init(&xg_q);
	setup_timer(&xg_lease_timer, xg_lease_fn, 0);
	hrtimer_init(&xg_hold_timer, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
	xg_hold_timer.function = xg_hold_fn;
	hrtimer_init(&xg_af_timer, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
	xg_af_timer.function = xg_af_fn;

	xg_napi = kzalloc(sizeof(*xg_napi) + 256, GFP_KERNEL);
	if (!xg_napi)
		return -ENOMEM;
	xg_dev = alloc_netdev(0, "xgro0", NET_NAME_UNKNOWN, xg_setup);
	if (!xg_dev) {
		err = -ENOMEM;
		goto out_napi;
	}
	netif_napi_add(xg_dev, xg_napi, xg_poll, XG_NAPI_WEIGHT);
	napi_enable(xg_napi);

	err = register_netdev(xg_dev);
	if (err)
		goto out_dev;

	rtnl_lock();
	/*
	 * register_netdevice adds NETIF_F_SOFT_FEATURES (GSO, GRO) to hw_features,
	 * which would let ethtool turn GRO off on xgro0: make it fixed.
	 */
	xg_dev->hw_features = 0;
	xg_dev->wanted_features = 0;
	xg_dev->features |= NETIF_F_GRO;
	err = netdev_rx_handler_register(xg_dev, xg_restore, NULL);
	rtnl_unlock();
	if (err)
		goto out_unreg;

	err = register_netdevice_notifier(&xg_nb);
	if (err)
		goto out_handler;

	pr_info("xlite_gro: loaded (disabled), ifname=%s\n", ifname);
	return 0;

out_handler:
	rtnl_lock();
	netdev_rx_handler_unregister(xg_dev);
	rtnl_unlock();
out_unreg:
	unregister_netdev(xg_dev);	/* never used yet: safe to undo at init */
	netif_napi_del(xg_napi);
	free_netdev(xg_dev);
	xg_dev = NULL;
	goto out_napi;
out_dev:
	netif_napi_del(xg_napi);
	free_netdev(xg_dev);
	xg_dev = NULL;
out_napi:
	kfree(xg_napi);
	xg_napi = NULL;
	return err;
}
module_init(xg_init);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("XLite software GRO for rmnet_data0 (MR1100, NTG9X50C_12.06.03.00)");
