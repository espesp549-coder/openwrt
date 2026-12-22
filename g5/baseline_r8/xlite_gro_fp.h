/* Generated from the device /proc/kallsyms of NTG9X50C_12.06.03.00, which run E
 * reproduced byte for byte (G0). R13: the module refuses to load if any address differs.
 * G4 checks that every undefined function symbol of the .ko is listed here. */
#define XG_FP_EXPORTED(X) \
	X(napi_gro_receive, 0xc064ae74UL) \
	X(napi_gro_flush, 0xc064a648UL) \
	X(napi_complete, 0xc064a6c4UL) \
	X(__napi_schedule, 0xc0647cb4UL) \
	X(netif_napi_add, 0xc0646ce8UL) \
	X(netif_napi_del, 0xc064853cUL) \
	X(netdev_rx_handler_register, 0xc0647388UL) \
	X(netdev_rx_handler_unregister, 0xc0649388UL) \
	X(register_netdevice_notifier, 0xc064792cUL) \
	X(unregister_netdevice_notifier, 0xc0647a7cUL) \
	X(alloc_netdev_mqs, 0xc064e7e0UL) \
	X(register_netdev, 0xc064e4d8UL) \
	X(unregister_netdev, 0xc064b718UL) \
	X(free_netdev, 0xc064e73cUL) \
	X(__dev_get_by_name, 0xc0646eecUL) \
	X(rtnl_lock, 0xc0658a4cUL) \
	X(rtnl_unlock, 0xc0658a58UL) \
	X(synchronize_net, 0xc06492b8UL) \
	X(kfree_skb, 0xc063bd74UL) \
	X(__pskb_pull_tail, 0xc063da2cUL) \
	X(ktime_get, 0xc0061fa4UL) \
	X(mod_timer, 0xc005bfbcUL) \
	X(del_timer, 0xc005bcc0UL) \
	X(init_timer_key, 0xc005b324UL) \
	X(kstrtoint, 0xc02339f4UL) \
	X(kallsyms_lookup_name, 0xc00733b8UL) \
	X(preempt_count_add, 0xc003b84cUL) \
	X(preempt_count_sub, 0xc003b778UL) \
	X(__local_bh_enable_ip, 0xc0021688UL) \
	X(kmem_cache_alloc_trace, 0xc00e2cd0UL) \
	X(kfree, 0xc00e3bf4UL) \
	X(printk, 0xc07dc6d0UL) \
	X(___ratelimit, 0xc02284a8UL) \
	X(param_get_int, 0xc00349c4UL) \
	X(param_set_int, 0xc0034a84UL) \
	X(param_get_ulong, 0xc0034a0cUL) \
	X(param_get_charp, 0xc0034a4cUL) \
	X(scnprintf, 0xc022c664UL) \
	X(strcmp, 0xc0229098UL) \
	X(netif_receive_skb, 0xc064a4b8UL) \
	X(msecs_to_jiffies, 0xc0059b64UL) \
	X(rtnl_is_locked, 0xc0658850UL) \
	X(warn_slowpath_fmt, 0xc001e7c0UL) \
	X(_test_and_set_bit, 0xc0223300UL) \
	X(jiffies_to_msecs, 0xc0059990UL) \
	X(dump_stack, 0xc07dd780UL) \
	X(pskb_expand_head, 0xc063d808UL) \
	X(local_clock, 0xc0042528UL) \
	X(hrtimer_init, 0xc005cc40UL) \
	X(hrtimer_start, 0xc005d514UL) \
	X(hrtimer_cancel, 0xc005d1acUL) \

#define XG_FP_STATIC(X) \
	X("ipa3_handle_rx", 0xc05b9760UL) \
	X("__netif_receive_skb_core", 0xc0648738UL) \
	X("dev_gro_receive", 0xc064a8f8UL) \
	X("tcp4_gro_receive", 0xc06c2e48UL) \
	X("ip_rcv", 0xc069ebe8UL) \
	X("rmnet_rx_handler", 0xc07d6298UL) \
	X("__rmnet_deliver_skb", 0xc07d5838UL) \

#define XG_FP_RELEASE "3.18.31"
#define XG_FP_VERSION "#1 PREEMPT Fri Oct 12 12:15:16 PDT 2018"
