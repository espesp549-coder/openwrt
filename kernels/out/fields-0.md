| sk_buff.next | r9 | PROVEN | __pskb_pull_tail dev_gro_receive dev_hard_start_xmit inet_gro_receive napi_gro_flush process_backlog and 5 more |
| sk_buff.dev | r9 | PROVEN | __copy_skb_header __netif_receive_skb_core __rmnet_deliver_skb _rmnet_map_ingress_handler dev_gro_receive ip_local_deliver and 5 more |
| sk_buff.len | r9 | PROVEN | __pskb_pull_tail __skb_splice_bits dev_gro_receive dev_hard_start_xmit inet_gro_complete inet_gro_receive and 16 more |
| sk_buff.cloned | r9 | PROVEN | __pskb_pull_tail __skb_splice_bits ip_rcv_finish pskb_expand_head skb_checksum_help skb_release_data and 1 more |
| sk_buff.ip_summed | r9 | PROVEN | _rmnet_map_ingress_handler dev_gro_receive ip_rcv skb_checksum_help skb_partial_csum_set skb_segment and 2 more |
| sk_buff.data | r9 | PROVEN | __alloc_skb __netif_receive_skb_core __pskb_pull_tail __rmnet_deliver_skb __skb_splice_bits _rmnet_map_ingress_handler and 19 more |
| sk_buff.users | r9 | PROVEN | __alloc_skb __netif_receive_skb_core __pskb_pull_tail ip_rcv kfree_skb pskb_expand_head |
| sk_buff.head | r10 | PROVEN | __alloc_skb __kfree_skb __netif_receive_skb_core __rmnet_deliver_skb dev_gro_receive inet_gro_complete and 14 more |
| sk_buff.pkt_type | r10 | PROVEN | __netif_receive_skb_core __rmnet_deliver_skb ip_rcv |
| sk_buff.csum_offset | r10 | PROVEN | skb_checksum_help skb_partial_csum_set |
| sk_buff.transport_header | r10 | PROVEN | __netif_receive_skb_core __rmnet_deliver_skb inet_gro_receive ip_rcv tcp_gro_receive tcp_gso_segment (not compiled: 17 functions, /home/ntgrbuild/tags/NTG9X50C_12.06.03.00/mdm9x50r12_core/apps_proc/oe-core/build/tmp-glib) |
| skb_shared_info.dataref | r9 | PROVEN | __alloc_skb __pskb_pull_tail __skb_splice_bits ip_rcv_finish pskb_expand_head skb_checksum_help and 3 more |
| skb_shared_info.gso_size | r10 | PROVEN | dev_gro_receive skb_checksum_help skb_gro_receive skb_segment tcp_gro_receive tcp_gso_segment |
| skb_shared_info.gso_type | r10 | PROVEN | tcp_gso_segment |
| sk_buff_head.qlen | r9 | PROVEN | process_backlog |
| net_device.netdev_ops | r9 | PROVEN | dev_hard_start_xmit register_netdevice |
| net_device.hw_features | r9 | PROVEN | register_netdevice |
| net_device.flags | r9 | PROVEN | ether_setup register_netdevice register_netdevice_notifier unregister_netdevice_notifier |
| net_device.type | r9 | PROVEN | ether_setup |
| net_device.addr_len | r9 | PROVEN | ether_setup register_netdevice |
| net_device.pcpu_refcnt | r9 | PROVEN | alloc_netdev_mqs free_netdev register_netdevice rmnet_associate_network_device |
| net_device.rx_handler | r10 | PROVEN | __netif_receive_skb_core netdev_rx_handler_register netdev_rx_handler_unregister rmnet_associate_network_device |
| net_device.stats | r10 | PROVEN | rmnet_vnd_rx_fixup |
| napi_struct.poll | r9 | PROVEN | net_rx_action netif_napi_add |
| packet_type.type | r10 | PROVEN | __netif_receive_skb_core dev_add_pack |
| packet_type.func | r10 | PROVEN | __netif_receive_skb_core |
| packet_type.af_packet_priv | r10 | NOT PROVEN |  |
| timer_list.entry | r9 | PROVEN | del_timer init_timer_key mod_timer run_timer_softirq |
| timer_list.function | r9 | PROVEN | mod_timer run_timer_softirq |
| notifier_block.notifier_call | r9 | PROVEN | notifier_call_chain |
| nf_hook_ops.pf | r10 | PROVEN | nf_register_hook |
| nf_hook_ops.priority | r10 | PROVEN | nf_iterate nf_register_hook |
