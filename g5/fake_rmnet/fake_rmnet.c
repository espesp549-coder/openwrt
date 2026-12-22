/*
 * fake_rmnet: TEST ONLY, for the QEMU G5 runs of xlite_gro r10 (the vanilla test kernel has no rmnet).
 *
 *   ns srv: fmodem0 (the "modem" side; the server sends on it)
 *       |  downlink: each packet is packed as a MAP frame (4-byte header, padding, optional
 *       |  8-byte checksum trailer) into one kmalloc'd buffer of up to 14 KB; flushed after
 *       v  16 packets or 1 ms, then netif_rx() on rmnet_ipa0 with protocol ETH_P_MAP
 *   rmnet_ipa0: rx_handler rmnet_rx_handler, rx_handler_data = struct rmnet_phys_ep_conf_s
 *       |  (the layout is taken from xlite_gro.c, XG_RMNET_BEGIN..END, at build time)
 *       v  deaggregate like net/rmnet_data: one alloc and one copy per frame
 *   rmnet_data0: netif_receive_skb() of each IP packet; uplink (xmit) goes straight to fmodem0
 *
 * Parameters (0644): ck 0 = no trailer, 1 = trailer with valid bit, 2 = trailer with valid bit clear;
 * loss_ppm, dup_ppm, reorder_ppm, corrupt_ppm (TCP payload byte flipped after the sender's checksum);
 * present (1 = rmnet_ipa0 and rmnet_data0 registered; write 0/1 to remove/add them).
 */
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/netdevice.h>
#include <linux/if_arp.h>
#include <linux/skbuff.h>
#include <linux/ip.h>
#include <linux/tcp.h>
#include <linux/hrtimer.h>
#include <linux/random.h>
#include <linux/rtnetlink.h>
#include <linux/time.h>
#include <net/checksum.h>
#include <net/ip.h>
#include "xg_layout.h"		/* struct rmnet_phys_ep_conf_s, copied from xlite_gro.c */

#ifndef ETH_P_MAP
#define ETH_P_MAP 0xDA1A
#endif
#define FR_AGG_MAX	(14 * 1024)
#define FR_AGG_PKTS	16
#define FR_MUX		1

static int ck = 1, loss_ppm, dup_ppm, reorder_ppm, corrupt_ppm;
module_param(loss_ppm, int, 0644);
module_param(dup_ppm, int, 0644);
module_param(reorder_ppm, int, 0644);
module_param(corrupt_ppm, int, 0644);
static unsigned long fr_badck, fr_buffers, fr_frames, fr_lost, fr_dup, fr_reord, fr_corrupt, fr_cmd, fr_delivered, fr_nomem, fr_unnecessary;
module_param(fr_buffers, ulong, 0444);
module_param(fr_badck, ulong, 0444);
module_param(fr_frames, ulong, 0444);
module_param(fr_lost, ulong, 0444);
module_param(fr_dup, ulong, 0444);
module_param(fr_reord, ulong, 0444);
module_param(fr_corrupt, ulong, 0444);
module_param(fr_cmd, ulong, 0444);
module_param(fr_delivered, ulong, 0444);
module_param(fr_nomem, ulong, 0444);
module_param(fr_unnecessary, ulong, 0444);

static struct net_device *fr_modem, *fr_ipa, *fr_data;
static struct rmnet_phys_ep_conf_s *fr_cfg;
static DEFINE_SPINLOCK(fr_lock);
static struct sk_buff *fr_agg, *fr_held;	/* buffer being filled; packet held back for reordering */
static int fr_agg_n;
static struct hrtimer fr_timer;

static bool fr_chance(int ppm)
{
	return ppm > 0 && (prandom_u32() % 1000000) < (u32)ppm;
}

static void fr_cfg_update(void)
{
	u32 f = RMNET_INGRESS_FORMAT_MAP | RMNET_INGRESS_FORMAT_DEAGGREGATION | RMNET_INGRESS_FORMAT_DEMUXING;

	if (ck)
		f |= RMNET_INGRESS_FORMAT_MAP_CKSUMV4;
	fr_cfg->ingress_data_format = f;
}

/* under fr_lock; returns the full buffer to send (outside the lock) or NULL */
static struct sk_buff *fr_take(void)
{
	struct sk_buff *s = fr_agg;

	fr_agg = NULL;
	fr_agg_n = 0;
	return s;
}

static void fr_send(struct sk_buff *s)	/* fr_ipa is read under fr_lock: fr_del_pair clears it there first */
{
	struct net_device *ipa;
	unsigned long fl;

	if (!s)
		return;
	spin_lock_irqsave(&fr_lock, fl);
	ipa = fr_ipa;
	if (!ipa || !(ipa->flags & IFF_UP)) {
		spin_unlock_irqrestore(&fr_lock, fl);
		kfree_skb(s);
		return;
	}
	s->dev = ipa;
	s->protocol = htons(ETH_P_MAP);
	skb_reset_mac_header(s);
	skb_reset_network_header(s);
	fr_buffers++;
	ipa->stats.rx_packets++;
	ipa->stats.rx_bytes += s->len;
	netif_rx(s);			/* only queues to the backlog */
	spin_unlock_irqrestore(&fr_lock, fl);
}

static struct sk_buff *fr_pack(const u8 *p, unsigned int len);

static enum hrtimer_restart fr_timer_fn(struct hrtimer *t)
{
	unsigned long fl;
	struct sk_buff *s;

	struct sk_buff *h, *f = NULL;

	spin_lock_irqsave(&fr_lock, fl);
	h = fr_held;			/* a packet held for reordering is not kept longer than 1 ms */
	fr_held = NULL;
	if (h)
		f = fr_pack(h->data, h->len);
	s = fr_take();
	spin_unlock_irqrestore(&fr_lock, fl);
	fr_send(f);
	fr_send(s);
	if (h)
		consume_skb(h);
	return HRTIMER_NORESTART;
}

/* one IP packet -> one MAP frame in the buffer; under fr_lock; returns a full buffer to send or NULL */
static struct sk_buff *fr_pack(const u8 *p, unsigned int len)
{
	unsigned int pad = (4 - (len & 3)) & 3, tl = ck ? 8 : 0, flen = 4 + len + pad + tl;
	struct sk_buff *full = NULL;
	u8 *d;

	if (fr_agg && fr_agg->len + flen > FR_AGG_MAX)
		full = fr_take();
	if (!fr_agg) {
		fr_agg = alloc_skb(FR_AGG_MAX + 64, GFP_ATOMIC);	/* kmalloc'd head, linear */
		if (!fr_agg) {
			fr_nomem++;
			return full;
		}
		skb_reserve(fr_agg, 64);
	}
	d = __skb_put(fr_agg, flen);
	d[0] = pad & 0x3f;			/* cd bit 0: data */
	d[1] = FR_MUX;
	d[2] = (len + pad) >> 8;
	d[3] = (len + pad) & 0xff;
	memcpy(d + 4, p, len);
	memset(d + 4 + len, 0, pad);
	if (tl) {	/* rmnet_map_dl_checksum_trailer_s; checksum_value as in harness/ck.c (checked against rmnet's own rule) */
		__sum16 v = csum_fold(csum_partial(p, len, 0));
		u8 *t = d + 4 + len + pad;

		t[0] = 0;
		t[1] = ck == 1 ? 1 : 0;	/* valid bit */
		t[2] = 0; t[3] = 0; t[4] = 0; t[5] = 0;
		memcpy(t + 6, &v, 2);
	}
	fr_frames++;
	if (++fr_agg_n >= FR_AGG_PKTS && !full)
		full = fr_take();
	return full;
}

static void fr_corrupt_pkt(struct sk_buff *skb)
{
	struct iphdr *iph = (struct iphdr *)skb->data;
	unsigned int hl, thl;

	if (skb->len < 41 || iph->version != 4 || iph->protocol != IPPROTO_TCP)
		return;
	hl = iph->ihl * 4;
	thl = ((struct tcphdr *)(skb->data + hl))->doff * 4;
	if (skb->len <= hl + thl)
		return;
	skb->data[hl + thl + prandom_u32() % (skb->len - hl - thl)] ^= 0x5a;
	fr_corrupt++;
}

/* downlink: the server sends on fmodem0 */
static netdev_tx_t fr_modem_xmit(struct sk_buff *skb, struct net_device *dev)
{
	struct sk_buff *out[3] = { NULL, NULL, NULL }, *hold = NULL;
	unsigned long fl;
	int n = 0, i, copies = 1;

	dev->stats.tx_packets++;
	dev->stats.tx_bytes += skb->len;
	if (skb_linearize(skb) || skb->len > 1600) {
		kfree_skb(skb);
		return NETDEV_TX_OK;
	}
	skb_orphan(skb);		/* no socket destructor: a held packet may be freed in the hrtimer (hard irq) */
	if (fr_chance(loss_ppm)) {
		fr_lost++;
		kfree_skb(skb);
		return NETDEV_TX_OK;
	}
	if (fr_chance(corrupt_ppm)) {
		/* the sender's skb is a TCP clone sharing data with its retransmit queue: corrupt a private copy,
		 * or every retransmission carries the same bad byte (r10 G5: TCP gave up after ~960 s) */
		struct sk_buff *c = skb_copy(skb, GFP_ATOMIC);

		consume_skb(skb);
		if (!c) {
			fr_nomem++;
			return NETDEV_TX_OK;
		}
		skb = c;
		fr_corrupt_pkt(skb);
	}
	if (fr_chance(dup_ppm)) {
		fr_dup++;
		copies = 2;
	}
	spin_lock_irqsave(&fr_lock, fl);
	if (!fr_held && fr_chance(reorder_ppm)) {	/* this one goes after the next one */
		fr_reord++;
		fr_held = skb;
		skb = NULL;
	} else if (fr_held) {
		hold = fr_held;
		fr_held = NULL;
	}
	if (skb)
		for (i = 0; i < copies; i++)
			out[n++] = fr_pack(skb->data, skb->len);
	if (hold)
		out[n++] = fr_pack(hold->data, hold->len);
	if ((fr_agg || fr_held) && !hrtimer_active(&fr_timer))
		hrtimer_start(&fr_timer, ktime_set(0, 1000000), HRTIMER_MODE_REL);
	spin_unlock_irqrestore(&fr_lock, fl);
	for (i = 0; i < n; i++)
		fr_send(out[i]);
	if (skb)
		consume_skb(skb);
	if (hold)
		consume_skb(hold);
	return NETDEV_TX_OK;
}

/* uplink: rmnet_data0 -> fmodem0, unchanged */
static netdev_tx_t fr_data_xmit(struct sk_buff *skb, struct net_device *dev)
{
	struct net_device *m = fr_modem;

	dev->stats.tx_packets++;
	dev->stats.tx_bytes += skb->len;
	if (!m || !(m->flags & IFF_UP) || skb->len < 20) {
		kfree_skb(skb);
		return NETDEV_TX_OK;
	}
	skb_orphan(skb);
	skb_scrub_packet(skb, !net_eq(dev_net(dev), dev_net(m)));
	skb->dev = m;
	skb->protocol = (skb->data[0] >> 4) == 6 ? htons(ETH_P_IPV6) : htons(ETH_P_IP);
	skb->pkt_type = PACKET_HOST;
	skb_reset_mac_header(skb);
	skb_reset_network_header(skb);
	m->stats.rx_packets++;
	m->stats.rx_bytes += skb->len;
	netif_rx(skb);
	return NETDEV_TX_OK;
}

static netdev_tx_t fr_ipa_xmit(struct sk_buff *skb, struct net_device *dev)
{
	kfree_skb(skb);
	return NETDEV_TX_OK;
}

static bool fr_tcp_sum_ok(struct sk_buff *n)
{
	const struct iphdr *iph = (const struct iphdr *)n->data;

	if (iph->protocol != IPPROTO_TCP || ip_is_fragment(iph))
		return false;
	return !csum_tcpudp_magic(iph->saddr, iph->daddr, n->len - iph->ihl * 4, IPPROTO_TCP,
				  csum_partial(n->data + iph->ihl * 4, n->len - iph->ihl * 4, 0));
}

/* net/rmnet_data: rmnet_rx_handler -> rmnet_map_deaggregate (one alloc + one copy per frame) -> deliver */
rx_handler_result_t rmnet_rx_handler(struct sk_buff **pskb)
{
	struct sk_buff *skb = *pskb;
	const struct rmnet_phys_ep_conf_s *cfg = rcu_dereference(skb->dev->rx_handler_data);
	unsigned int tl;

	if (!cfg || skb->protocol != htons(ETH_P_MAP)) {
		kfree_skb(skb);
		return RX_HANDLER_CONSUMED;
	}
	tl = cfg->ingress_data_format & (RMNET_INGRESS_FORMAT_MAP_CKSUMV3 | RMNET_INGRESS_FORMAT_MAP_CKSUMV4) ? 8 : 0;
	if (skb_linearize(skb)) {
		kfree_skb(skb);
		return RX_HANDLER_CONSUMED;
	}
	while (skb->len > 4) {
		const u8 *p = skb->data;
		unsigned int plen = ((unsigned int)p[2] << 8) | p[3], flen = 4 + plen + tl;
		unsigned int pad = (p[0] & 0x3f) + cfg->tail_spacing, len;
		const struct rmnet_logical_ep_conf_s *ep = &cfg->muxed_ep[p[1]];
		struct net_device *out = ep->egress_dev;
		struct sk_buff *n;

		if (!plen || flen > skb->len || pad >= plen)
			break;			/* malformed: drop the rest, like rmnet */
		len = plen - pad;
		if (p[0] & 0x80) {
			fr_cmd++;
		} else if (ep->refcount && ep->rmnet_mode == RMNET_EPMODE_VND && out && (out->flags & IFF_UP)) {
			n = alloc_skb(len + 64, GFP_ATOMIC);
			if (!n) {
				fr_nomem++;
			} else {
				skb_reserve(n, 64);
				memcpy(__skb_put(n, len), p + 4, len);
				n->dev = out;
				n->protocol = (n->data[0] >> 4) == 6 ? htons(ETH_P_IPV6) : htons(ETH_P_IP);
				skb_reset_mac_header(n);
				skb_reset_network_header(n);
				n->ip_summed = CHECKSUM_NONE;
				/* __rmnet_map_ingress_handler: valid trailer -> UNNECESSARY when the sum matches, else the frame is freed
				 * (RMNET_STATS_SKBFREE_INGRESS_BAD_MAP_CKSUM); valid bit clear -> CHECKSUM_NONE */
				if (tl && (p[4 + plen + 1] & 1) && n->data[9] == IPPROTO_TCP) {
					if (!fr_tcp_sum_ok(n)) {
						fr_badck++;
						kfree_skb(n);
						__skb_pull(skb, flen);
						continue;
					}
					n->ip_summed = CHECKSUM_UNNECESSARY;
					fr_unnecessary++;
				}
				out->stats.rx_packets++;	/* rmnet_vnd_rx_fixup */
				out->stats.rx_bytes += len;
				fr_delivered++;
				netif_receive_skb(n);
			}
		}
		__skb_pull(skb, flen);
	}
	consume_skb(skb);
	return RX_HANDLER_CONSUMED;
}

static int fr_open(struct net_device *dev) { netif_start_queue(dev); return 0; }
static int fr_stop(struct net_device *dev) { netif_stop_queue(dev); return 0; }

static const struct net_device_ops fr_modem_ops = { .ndo_open = fr_open, .ndo_stop = fr_stop, .ndo_start_xmit = fr_modem_xmit };
static const struct net_device_ops fr_data_ops = { .ndo_open = fr_open, .ndo_stop = fr_stop, .ndo_start_xmit = fr_data_xmit };
static const struct net_device_ops fr_ipa_ops = { .ndo_open = fr_open, .ndo_stop = fr_stop, .ndo_start_xmit = fr_ipa_xmit };

static void fr_setup(struct net_device *dev)
{
	dev->type = ARPHRD_NONE;		/* raw IP, like rmnet_data */
	dev->flags = IFF_POINTOPOINT | IFF_NOARP;
	dev->hard_header_len = 0;
	dev->addr_len = 0;
	dev->mtu = 1500;
	dev->tx_queue_len = 1000;
	dev->features = 0;			/* no SG, no checksum offload, no TSO: MSS-sized, fully summed packets */
	dev->hw_features = 0;
	dev->destructor = free_netdev;
}

static struct net_device *fr_new(const char *name, const struct net_device_ops *ops)
{
	struct net_device *d = alloc_netdev(0, name, NET_NAME_UNKNOWN, fr_setup);

	if (!d)
		return NULL;
	d->netdev_ops = ops;
	if (register_netdevice(d)) {
		free_netdev(d);
		return NULL;
	}
	return d;
}

static int fr_add_pair(void)		/* rtnl */
{
	fr_data = fr_new("rmnet_data0", &fr_data_ops);
	fr_ipa = fr_new("rmnet_ipa0", &fr_ipa_ops);
	if (!fr_data || !fr_ipa)
		return -ENOMEM;
	fr_cfg->dev = fr_ipa;
	fr_cfg->muxed_ep[FR_MUX].refcount = 1;
	fr_cfg->muxed_ep[FR_MUX].rmnet_mode = RMNET_EPMODE_VND;
	fr_cfg->muxed_ep[FR_MUX].mux_id = FR_MUX;
	fr_cfg->muxed_ep[FR_MUX].egress_dev = fr_data;
	fr_cfg_update();
	return netdev_rx_handler_register(fr_ipa, rmnet_rx_handler, fr_cfg);
}

static void fr_del_pair(void)		/* rtnl */
{
	struct net_device *ipa = fr_ipa, *data = fr_data;
	unsigned long fl;
	struct sk_buff *s, *h;

	hrtimer_cancel(&fr_timer);
	spin_lock_irqsave(&fr_lock, fl);
	fr_ipa = NULL;			/* no new buffer reaches rmnet_ipa0 after this */
	fr_data = NULL;
	s = fr_take();
	h = fr_held;
	fr_held = NULL;
	spin_unlock_irqrestore(&fr_lock, fl);
	kfree_skb(s);
	kfree_skb(h);
	if (ipa)
		unregister_netdevice(ipa);	/* rx_handler unregistered, backlog purged, synchronize_net */
	fr_cfg->muxed_ep[FR_MUX].egress_dev = NULL;
	if (data)
		unregister_netdevice(data);
}

static int present = 1;
static int fr_set_present(const char *val, const struct kernel_param *kp)
{
	int v, err = kstrtoint(val, 0, &v);

	if (err || (v != 0 && v != 1))
		return -EINVAL;
	if (!fr_cfg || !fr_modem)
		return -EAGAIN;		/* not at insmod */
	rtnl_lock();
	if (v && !fr_ipa)
		err = fr_add_pair();
	else if (!v && fr_ipa)
		fr_del_pair();
	rtnl_unlock();
	synchronize_net();
	if (!err)
		present = v;
	return err;
}
static const struct kernel_param_ops fr_present_ops = { .set = fr_set_present, .get = param_get_int };
module_param_cb(present, &fr_present_ops, &present, 0644);

static int fr_set_ck(const char *val, const struct kernel_param *kp)
{
	int err = param_set_int(val, kp);

	if (!err && fr_cfg)
		fr_cfg_update();
	return err;
}
static const struct kernel_param_ops fr_ck_ops = { .set = fr_set_ck, .get = param_get_int };
module_param_cb(ck, &fr_ck_ops, &ck, 0644);

static int __init fr_init(void)
{
	int err;

	fr_cfg = kzalloc(sizeof(*fr_cfg), GFP_KERNEL);
	if (!fr_cfg)
		return -ENOMEM;
	hrtimer_init(&fr_timer, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
	fr_timer.function = fr_timer_fn;
	rtnl_lock();
	fr_modem = fr_new("fmodem0", &fr_modem_ops);
	err = fr_modem ? fr_add_pair() : -ENOMEM;
	rtnl_unlock();
	if (err)
		return err;	/* test module: what was registered stays (no exit function) */
	pr_info("fake_rmnet: fmodem0 -> MAP -> rmnet_ipa0 (rmnet_rx_handler) -> rmnet_data0, ck=%d, sizeof(cfg)=%zu\n",
		ck, sizeof(*fr_cfg));
	return 0;
}
module_init(fr_init);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("TEST ONLY: rmnet stand-in for the xlite_gro QEMU tests");
