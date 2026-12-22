| sk_buff.prev | r9 | PROVEN | napi_gro_flush process_backlog skb_segment |
| sk_buff.cb | r9 | PROVEN | __copy_skb_header dev_gro_receive inet_gro_receive ip_rcv ip_rcv_finish napi_gro_flush and 7 more |
| sk_buff.data_len | r9 | PROVEN | __pskb_pull_tail __skb_splice_bits dev_gro_receive inet_gro_receive ip_rcv napi_gro_frags and 8 more |
| sk_buff.head_frag | r9 | PROVEN | __skb_splice_bits pskb_expand_head skb_gro_receive |
| sk_buff.protocol | r9 | PROVEN | __netif_receive_skb_core _rmnet_map_ingress_handler dev_gro_receive napi_gro_frags rmnet_ingress_handler (not compiled: 17 functions, /home/ntgrbuild/tags/NTG9X50C_12.06.03.00/mdm9x50r12_core/apps_proc/oe-core/build/tmp-glib) |
| sk_buff.truesize | r9 | PROVEN | __alloc_skb skb_gro_receive skb_segment tcp_gso_segment |
| sk_buff.end | r9 | PROVEN | __alloc_skb __netif_receive_skb_core __pskb_pull_tail __skb_splice_bits dev_gro_receive ip_rcv and 11 more |
| sk_buff.tail | r10 | PROVEN | __alloc_skb __pskb_pull_tail ip_rcv napi_get_frags pskb_expand_head rmnet_map_deaggregate and 4 more |
| sk_buff.csum_start | r10 | PROVEN | skb_checksum_help skb_partial_csum_set |
| sk_buff.network_header | r10 | PROVEN | __netif_receive_skb_core __rmnet_deliver_skb dev_gro_receive inet_gro_receive ip_local_deliver ip_rcv and 2 more (not compiled: 17 functions, /home/ntgrbuild/tags/NTG9X50C_12.06.03.00/mdm9x50r12_core/apps_proc/oe-core/build/tmp-glib) |
| sk_buff.mac_header | r10 | PROVEN | __netif_receive_skb_core __rmnet_deliver_skb dev_gro_receive napi_gro_frags (not compiled: 17 functions, /home/ntgrbuild/tags/NTG9X50C_12.06.03.00/mdm9x50r12_core/apps_proc/oe-core/build/tmp-glib) |
| skb_shared_info.nr_frags | r10 | PROVEN | __pskb_pull_tail __skb_splice_bits pskb_expand_head skb_gro_receive skb_release_data skb_segment |
| skb_shared_info.gso_segs | r10 | PROVEN | ip_rcv tcp_gso_segment |
| skb_shared_info.frags | r10 | PROVEN | __pskb_pull_tail __skb_splice_bits pskb_expand_head skb_gro_receive skb_release_data skb_segment |
| net_device.name | r9 | PROVEN | __dev_get_by_name __rmnet_deliver_skb _rmnet_map_ingress_handler alloc_netdev_mqs netif_napi_add register_netdevice and 4 more |
| net_device.features | r9 | PROVEN | __rmnet_deliver_skb dev_gro_receive register_netdevice |
| net_device.wanted_features | r9 | PROVEN | register_netdevice |
| net_device.mtu | r9 | PROVEN | ether_setup |
| net_device.hard_header_len | r9 | PROVEN | dev_gro_receive ether_setup |
| net_device.tx_queue_len | r9 | PROVEN | ether_setup |
| net_device.nd_net | r9 | PROVEN | alloc_netdev_mqs ip_rcv ip_rcv_finish register_netdevice |
| net_device.rx_handler_data | r10 | PROVEN | netdev_rx_handler_register netdev_rx_handler_unregister rmnet_ingress_handler |
| napi_struct.state | r9 | PROVEN | napi_complete net_rx_action netif_napi_add process_backlog |
| net_device_ops.ndo_start_xmit | r9 | PROVEN | dev_hard_start_xmit |
| packet_type.dev | r10 | PROVEN | __netif_receive_skb_core |
| packet_type.id_match | r10 | NOT PROVEN |  |
| hrtimer.function | r9 | PROVEN | __run_hrtimer |
| timer_list.expires | r9 | PROVEN | mod_timer |
| timer_list.data | r9 | PROVEN | run_timer_softirq |
| nf_hook_ops.hook | r10 | PROVEN | nf_iterate |
| nf_hook_ops.hooknum | r10 | PROVEN | nf_register_hook |
