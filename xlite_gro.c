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
#include <linux/jiffies.h>
#include <linux/ktime.h>
#include <linux/kallsyms.h>
#include <linux/utsname.h>
#include <linux/bottom_half.h>
#include <net/net_namespace.h>
#include <net/ip.h>
#include <asm/unaligned.h>

#include "xlite_gro_fp.h"

#define XG_NAPI_WEIGHT	64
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

static int lease_ms = 15000;
module_param(lease_ms, int, 0644);
MODULE_PARM_DESC(lease_ms, "stop diverting if renew is not written within this time");

/* counters (0444: read only from user space) */
static unsigned long rx_seen, rx_diverted, gro_delivered, trips, lease_expired;
static unsigned long attach_cnt, detach_cnt, attach_fail, dropped_detach, probe_mergeable, probe_eligible;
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

struct xg_flow {			/* probe_mergeable: last packet of a flow */
	__be32 saddr, daddr;
	__be32 ports;
	u32 next_seq;
	u16 id;
	u8 doff;
	u8 valid;
};
static struct xg_flow xg_flows[XG_PROBE_SLOTS];

/* ---- helpers --------------------------------------------------------------- */

static void xg_trip(const char *why)
{
	if (!xg_divert)
		return;
	xg_divert = 0;
	trips++;
	pr_warn_ratelimited("xlite_gro: trip (%s), diverting stopped\n", why);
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
 * probe_only: count packets that GRO could merge with the previous packet of
 * the same flow (same 4-tuple, contiguous sequence, IP ID equal or +1 with DF,
 * same TCP header length; af_inet.c 1394-1397, tcp_offload.c). O(1), no
 * allocation, the skb is not changed.
 */
static void xg_probe(struct sk_buff *skb)
{
	const struct iphdr *iph;
	const struct tcphdr *th;
	struct xg_flow *f;
	unsigned int thlen, plen;
	__be32 saddr, daddr, ports;
	u32 seq, h;
	u16 id;

	if (!pskb_may_pull(skb, sizeof(struct iphdr) + sizeof(struct tcphdr)))
		return;
	iph = (const struct iphdr *)skb->data;
	th = (const struct tcphdr *)(skb->data + sizeof(struct iphdr));
	thlen = th->doff * 4;
	if (thlen < sizeof(struct tcphdr) ||
	    (unsigned int)ntohs(iph->tot_len) < sizeof(struct iphdr) + thlen)
		return;
	plen = (unsigned int)ntohs(iph->tot_len) - sizeof(struct iphdr) - thlen;
	if (!plen)
		return;				/* pure ACK: nothing to merge */
	probe_eligible++;
	/* skb->data may be only 2-byte aligned: 32-bit fields via get_unaligned */
	saddr = get_unaligned(&iph->saddr);
	daddr = get_unaligned(&iph->daddr);
	ports = get_unaligned((const __be32 *)&th->source);
	seq = ntohl(get_unaligned(&th->seq));
	id = ntohs(iph->id);
	h = (__force u32)saddr ^ (__force u32)daddr ^ (__force u32)ports;
	h ^= h >> 16;
	f = &xg_flows[h & (XG_PROBE_SLOTS - 1)];
	if (f->valid && f->saddr == saddr && f->daddr == daddr &&
	    f->ports == ports && f->next_seq == seq &&
	    f->doff == th->doff && (iph->frag_off & htons(IP_DF)) &&
	    (id == f->id || id == (u16)(f->id + 1)))
		probe_mergeable++;
	f->saddr = saddr;
	f->daddr = daddr;
	f->ports = ports;
	f->next_seq = seq + plen;
	f->id = id;
	f->doff = th->doff;
	f->valid = 1;
}

/* ---- rx_handler on rmnet_data0 -------------------------------------------- */

static rx_handler_result_t xg_rx(struct sk_buff **pskb)
{
	struct sk_buff *skb = *pskb;
	unsigned int qlen;

	if (skb == xg_restoring) {	/* our own skb, second round after xg_restore */
		xg_restoring = NULL;
		return RX_HANDLER_PASS;
	}
	rx_seen++;
	if (!xg_eligible(skb))
		return RX_HANDLER_PASS;
	if (probe_only) {
		xg_probe(skb);
		if (skb_queue_empty(&xg_q))
			return RX_HANDLER_PASS;
		/* queue still draining from an earlier real-mode period: keep order */
	} else if (!xg_divert && skb_queue_empty(&xg_q)) {
		return RX_HANDLER_PASS;
	}
	qlen = skb_queue_len(&xg_q);
	if (qlen >= (unsigned int)max_queue) {
		xg_trip("max_queue");
		if (qlen >= 2 * (unsigned int)max_queue)
			return RX_HANDLER_PASS;	/* hard bound on memory */
	}
	skb->dev = xg_dev;
	__skb_queue_tail(&xg_q, skb);
	rx_diverted++;
	if (!qlen)
		napi_schedule(xg_napi);	/* NET_RX softirq: R7 holds */
	return RX_HANDLER_CONSUMED;
}

/* ---- rx_handler on xgro0: give the packet back to rmnet_data0 ------------- */

static rx_handler_result_t xg_restore(struct sk_buff **pskb)
{
	struct sk_buff *skb = *pskb;
	struct net_device *dev = xg_attached;

	if (!dev) {			/* detached: never point at a departing device */
		dropped_detach++;
		kfree_skb(skb);
		return RX_HANDLER_CONSUMED;
	}
	skb->dev = dev;
	gro_delivered++;
	xg_restoring = skb;
	return RX_HANDLER_ANOTHER;
}

/* ---- NAPI poll -------------------------------------------------------------- */

static int xg_poll(struct napi_struct *napi, int budget)
{
	struct sk_buff *skb;
	ktime_t t0 = ktime_get();
	int work = 0;

	while (work < budget && (skb = __skb_dequeue(&xg_q)) != NULL) {
		napi_gro_receive(napi, skb);
		work++;
	}
	if (work < budget) {
		napi_complete(napi);	/* flushes GRO; delivery goes through xg_restore */
		/*
		 * xg_rx schedules only on the 0->1 queue transition: if anything was
		 * queued after the loop, schedule again so the queue can never be left
		 * with no NAPI pending (F1). NET_RX softirq context: R7 holds.
		 */
		if (!skb_queue_empty(&xg_q))
			napi_schedule(napi);
	}
	if (ktime_to_ns(ktime_sub(ktime_get(), t0)) > (s64)max_poll_us * 1000)
		xg_trip("max_poll_us");
	return work;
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
	netdev_rx_handler_unregister(dev);	/* waits in synchronize_net */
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
		if (skb_queue_empty(&xg_q)) {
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
	if (xg_divert && time_after(jiffies, xg_last_renew + msecs_to_jiffies(lease_ms))) {
		xg_divert = 0;
		lease_expired++;
		pr_warn_ratelimited("xlite_gro: lease expired, diverting stopped\n");
		if (!skb_queue_empty(&xg_q))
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
	switch (event) {
	case NETDEV_REGISTER:
	case NETDEV_CHANGENAME:
		if (dev == xg_attached) {
			if (strcmp(dev->name, ifname))
				xg_detach();	/* renamed away */
		} else if (xg_want && !xg_attached && !strcmp(dev->name, ifname)) {
			xg_attach(dev);
		}
		break;
	case NETDEV_UNREGISTER:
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

/* ---- init (no exit, R2) ---------------------------------------------------------- */

static int __init xg_init(void)
{
	int err;

	err = xg_fingerprint();
	if (err)
		return err;
	if (max_queue < 16 || max_queue > 4096 || max_poll_us < 100 || lease_ms < 1000)
		return -EINVAL;

	__skb_queue_head_init(&xg_q);
	setup_timer(&xg_lease_timer, xg_lease_fn, 0);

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
