# G3: xlite_gro implementation notes

## Files
| file | what it is |
|---|---|
| `xlite_gro.c` (598 lines, revision 2: F1–F4 of G4-REVIEW-1) | the module |
| `xlite_gro_fp.h` | R13 table: 44 exported functions plus 7 static functions, with their addresses taken from the device kallsyms (the same values as run E's System.map, since G0 is byte-identical) |
| `Kbuild` | `obj-m := xlite_gro.o`, `ccflags-y := -Wall -Wextra` |
| `module.sh` | G3 build and G4 static checks inside the G0 container |

## How to run it in CI
1. Put the `xlite_gro/` folder in the repo root.
2. In `build.sh`, right before `echo "== compare"`, add:
```bash
cp -r /w/xlite_gro /work/xlite_gro_src
bash /work/xlite_gro_src/module.sh "$KDIR" "$KO" "$CROSS" "$OUT" /w/g0/devinfo.txt | tee $OUT/module-g4.txt
```
- It uses the same srctree and `O=` paths, and the same compiler as the verified kernel build.
- Steps: `modules_prepare`, then `M=/work/xlite_gro` built **twice** (the two sha256 must be equal), then the G4 checks.
- Output goes to `g0-out/module/`.

**Checks module.sh performs (G4), each a hard fail:**
- **Warnings:** 0 in `xlite_gro.c`. Warnings from kernel headers under `-Wextra` are listed separately in `warnings-all.txt` for review. 3.18 headers have unused-parameter warnings in static inlines, so a literal "0 warnings in total" is not reachable with `-Wextra`.
- **modinfo:**
  - vermagic exactly `3.18.31 preempt mod_unload ARMv7 p2v8`;
  - `license=GPL`;
  - an empty `depends=`.
- **No `cleanup_module`** (R2).
- **`nm -u`:**
  - every symbol must be in the device's exported list (R6);
  - every function must also be in the R13 table;
  - only data objects or compiler-emitted symbols may be in the small allow-list: `jiffies`, `init_uts_ns`, `init_net`, `kmalloc_caches`, `__stack_chk_guard`, `__stack_chk_fail`, `param_ops_*`;
  - `__local_bh_disable_ip` must not appear.
- **Source greps:** `GFP_KERNEL` only inside `xg_init`; the sleep/mutex/vmalloc grep is saved for review.

## Design as implemented (G2 rev 2 plus the owner decisions)
- **`xgro0`:**
  - `alloc_netdev(0, "xgro0", NET_NAME_UNKNOWN, xg_setup)`; `type ARPHRD_NONE`, `hard_header_len 0`, `IFF_NOARP`; `ndo_start_xmit` frees the skb;
  - registered, never brought up, never unregistered;
  - its rx_handler is `xg_restore`.
  - **Correction to G2 rev 2:** `register_netdevice` itself adds `NETIF_F_SOFT_FEATURES` (GSO and GRO) to `hw_features` (`dev.c` 6339–6340; `netdev_features.h` 170). That would let ethtool switch GRO off on `xgro0`. Under rtnl after registration, init therefore sets `hw_features = 0` and `wanted_features = 0` and keeps `NETIF_F_GRO` in `features`. As a result, `ethtool -k xgro0` should show GRO as on and **[fixed]**; G5 checks it.
- **Attach only when enabled:**
  - writing `enabled=1` takes rtnl, attaches if `ifname` exists, and otherwise the notifier attaches it on `NETDEV_REGISTER`/`CHANGENAME`;
  - writing `enabled=0` first drains the queue through the NAPI, then runs the full detach sequence.
    - `xg_drain` runs up to 32 passes of `local_bh_disable`, `napi_schedule`, `local_bh_enable`; each pass polls at most 64 packets.
    - **No loss up to 32 × 64 = 2,048 queued packets.** That is more than the 2 × `max_queue` = 1,024 hard bound at the default.
    - Anything still queued after that is dropped by detach and counted in `dropped_detach` (F2).
  - `NETDEV_UNREGISTER` of the attached device also detaches.
  - Detach drops queued packets and GRO-held packets (counted in `dropped_detach`) only when the device goes away.
- **Trips and lease expiry:** they clear `divert` only. The device stays attached and the queue drains in order; the panel then writes `enabled=0` to detach.
  - A trip fires at `max_queue` (still queued, to keep order) or at `max_poll_us`.
  - There is a hard bound at `2 × max_queue`: beyond it, packets pass.
- **No hrtimer.** The first queued packet calls `napi_schedule` from NET_RX softirq context.
  - After `napi_complete`, the poll checks the queue again and schedules once more if it is not empty (F1). The queue can never be left with no NAPI pending.
  - The lease timer is a `timer_list` (TIMER softirq), set again every 1 s while enabled.
  - `napi_schedule` outside softirq context happens only in `xg_drain`, between `local_bh_disable` and `local_bh_enable` (R7).
- **Recognising our own skb on its second pass:** `xg_restore` records it in `xg_restoring`, and `xg_rx` passes exactly that skb.
  - This works in every case, including the GRO flush that `net_rx_action` does outside our poll (`dev.c` around 4700, `napi_gro_flush(n, HZ >= 1000)` when the weight is used up).
  - An `in_poll` flag would miss that case, so it is not used.
- **`probe_only`:**
  - counts `rx_seen`, `probe_eligible` (TCP segments with payload that reach the flow table) and `probe_mergeable`, using a fixed 64-entry table in .bss, O(1) per packet;
  - **the panel shows `probe_mergeable / probe_eligible`** (F3);
  - 32-bit header fields (`saddr`, `daddr`, ports, `seq`) are read with `get_unaligned` (F4).
  - never queues, except to keep the order while an earlier real-mode queue drains.
- **Parameters:** `ifname` (0444), `enabled`, `probe_only`, `max_queue` (512; init refuses values outside 16–4096), `max_poll_us` (5000; at least 100), `lease_ms` (15000; at least 1000), `renew`.
  - `enabled` can **not** be set at insmod time: the setter returns `-EAGAIN` before init has run, so `insmod … enabled=1` fails by design.
- **Counters (0444):** `rx_seen`, `rx_diverted`, `gro_delivered`, `trips`, `lease_expired`, `attach`, `detach`, `attach_fail`, `dropped_detach`, `probe_eligible`, `probe_mergeable`.

## R5: direct struct member access, listed in full for the owner
The module is compiled against the G0-verified headers, so every offset below is the tree's own. None is hard-coded.
- **`sk_buff`:**
  - `skb->protocol`, `skb->data` (after `pskb_may_pull`);
  - `skb->dev` (G1 answer 1 proves it is needed: it is set to `xgro0` and back).
- **`iphdr` / `tcphdr` fields:** read only, after `pskb_may_pull`.
- **`net_device`:**
  - `dev->name` (notifier, `strcmp` with `ifname`);
  - in `xg_setup`, our own device only: `netdev_ops`, `type`, `hard_header_len`, `addr_len`, `mtu`, `flags`, `tx_queue_len`, `features`, `hw_features`;
  - after registration, under rtnl: `xg_dev->hw_features`, `wanted_features`, `features`;
  - `dev_net(dev)` (inline).
- **`init_uts_ns.name.release` / `.version`:** R13, read only.
- **Not touched:** `napi_struct` internals; `rmnet_data0`'s features or anything else of rmnet.

## Checked here, not in CI
- `clang -fsyntax-only` with `-Wall -Wextra` for armv7a, against vanilla 3.18.31 headers plus this tree's `netdevice.h`, `skbuff.h`, `rmnet_data.h`, `include/generated` and `arch/arm/include/generated`: **0 errors**. The only warning is clang's own about the `module_init` macro, which gcc does not emit.
- The real compile is gcc 4.9.2 in CI (module.sh).
- Nothing has been compiled with gcc or run yet.

## Open items for G5 (tests 1–13 plus C2)
- **F5:** after a trip under sustained load, the queue keeps taking packets while it is not empty (to keep order). G5 measures the time from the trip to the first `RX_HANDLER_PASS` under bulk load, and reports it.
- **`max_poll_us` = 5000 includes the full stack work for up to 64 packets per poll** (ip_rcv, TCP). G5 must show whether this trips under bulk load on the A7. If it does, the fix is a lower NAPI weight, not a higher limit.
- **Attach/detach while packets flow** (test 12), **load before the device exists** (test 13), the **airplane-mode cycle** on the device (C3), and the **`dropped_detach` counter** in the panel (C4).
- **The first load on the owner's router is with `enabled=0`,** with a 10-minute logread/dmesg capture (C1).

## Revision 4 (cloned/shared skb guard)
- **Why:** the owner's earlier test (`ethtool -K rmnet_data0 gro on`) crashed the router under load (speed rose to ~5 Mbit/s, then reboot). That matches GRO merging cloned skbs: GRO rewrites `skb_shared_info`, which clones share. Qualcomm's later rmnet copies TCP skbs on deaggregation for this reason. The owner's lab notes say deaggregation happens in IPA (`deagg_count` 0,0), so whether IPA hands over clones is unknown until measured.
- **What changed in `xg_rx`** (right after `xg_eligible`, before probe or divert):
  - `skb_shared(skb)` → `rx_shared++`, `RX_HANDLER_PASS` (never touch an skb someone else holds).
  - `skb_cloned(skb)` → `rx_cloned++`; in real mode `skb_unclone(skb, GFP_ATOMIC)` gives it a private head before it can reach GRO; on allocation failure `unclone_fail++` and `RX_HANDLER_PASS`.
  - `probe_only` only counts: it never modifies the skb.
- **New counters (0444):** `rx_cloned`, `rx_shared`, `unclone_fail`.
- **R13:** `pskb_expand_head` (called by the inline `skb_unclone`) added at `0xc063d808`, read from the device `/proc/kallsyms` (`c063d808 T pskb_expand_head`). `gen_fp.py` lists it too, plus `jiffies_to_msecs` and `dump_stack`, so the QEMU table matches the device table name for name.
- **Decision rule for the owner (from test 2 / C1 in probe mode):** `rx_cloned / probe_eligible` near 0 → the guard costs nothing. Near 100% → every merged packet pays one copy; G5 test 3 and C2 must show the net CPU gain is still positive before enabling.
- **Ordering note:** a PASS on `rx_shared` or `unclone_fail` while the queue is non-empty can reorder that one packet ahead of queued ones (same as the existing 2×max_queue bound). TCP tolerates it; both counters show how often it happens.

## Files of revision 4 (use these, all from one folder)
- `xlite_gro.c` = revision 3 (XG_FP_FILE switch for G5) + the guard above.
- `xlite_gro_fp.h` = the loose revision-3 table (adds `jiffies_to_msecs`, `dump_stack`) + `pskb_expand_head`.
- `module.sh` = the loose revision-3 script (allow-list adds `__aeabi_unwind_cpp_pr0/pr1`).
- `Kbuild` = revision 3 (XG_FP for G5 builds).
- `gen_fp.py` = revision 3 + the three names above.

## Revision 5 (no-benefit trip)
- **Why (G5 phase 2, QEMU):** with `enabled=1`, test 3 merged only 1.44-1.52 and was slower than `enabled=0`; test 4 (50 parallel downloads) showed RT throttling and rcu_preempt stalls, and 4/50 downloads returned 0 bytes. T4C showed none of this without the module or with `enabled=0`. Every skb arrived cloned (100%), so each paid an unclone plus the extra receive pass, with little merging: the module added cost without benefit and starved user space on the single core. `max_queue` and `max_poll_us` never tripped, because each poll stays short; the cost is the sum of many short polls.
- **What:** the lease timer (`timer_list`, once a second, runs even when user space starves) compares the last second's `rx_diverted` and `gro_delivered`. If at least `min_merge_pkts` (2000) were diverted and the ratio is below `min_ratio_x10`/10 (default 2.0), it trips with reason `no_merge` (`trips_nomerge++`, `trips++`). As for any trip, the queue drains in order and the device stays attached.
- **The window starts when `enabled=1` is written:** the snapshots are reset under `local_bh_disable`, so an older period cannot cause a false trip.
- **Parameters:** `min_ratio_x10` (10-100, default 20) and `min_merge_pkts` (at least 100, default 2000). Both are checked at init.
- **No new kernel symbols:** `fp.h` and `gen_fp.py` are unchanged.
- **Expected in G5:** test 4 trips with `no_merge` within 1-2 s, with no stall lines and 50/50 sha256. Test 3 in QEMU will likely trip too (ratio about 1.5); that is the intended result there, because QEMU cannot show device merging (shared vCPU, cloned skbs). The real merge ratio is measured on the device.

## Revision 6 (G5)
- `xg_rx`: `skb_unclone(GFP_ATOMIC)` moved after the divert decision. It now runs for every skb
  that is queued for GRO (any mode) and for no other. r5 copied every cloned eligible packet
  even while not diverting (after a no_merge, lease or max_queue trip, or with enabled=1 and
  the trip already taken): G5 group A, run 50767145147, `rx_cloned` +746293 against
  `rx_diverted` +6063 during one 1 GB download, and the download after the trip took 145518 ms
  against 95335 ms with enabled=0.
- Also closes a gap: in probe_only mode a packet queued behind a draining queue reached GRO
  without unclone.
- No new kernel symbols (skb_unclone -> pskb_expand_head, already in the R13 table).

## Revision 7
- P1 diagnostics, always counted: reasons a packet can't merge (miss_new, slot_collision, seq_gap_fwd, seq_back, id_jump, id_fixed, no_df, ttl_tos_diff, doff_diff, psh_set), an ip_summed histogram, flows_max, NAPI batch stats, and ns spent in unclone/gro/restore timed with local_clock.
- P2 idfix (default 0): atomic TCP only (DF=1, MF=0, offset 0, ihl=5). The IP ID is set to a per-flow +1 sequence and the IP checksum is fixed with csum_replace2. The TCP checksum is untouched. Per RFC 6864 §4.1 the ID of an atomic datagram carries no meaning.
- P3 hold_us/hold_pkts (default off): an hrtimer delays napi_schedule for up to 500 us; xg_poll then groups the batch by flow, keeping arrival order within each flow, with fixed arrays and no allocation.
- P4 poll_budget (8..64, default 64) and poll_overrun_n (default 1 = r6 behaviour); poll_overruns counts polls over max_poll_us.
- Probe accounting is stricter than r6: a repeated IP ID (id_fixed) now counts as not mergeable.
- New R13 symbols: local_clock, hrtimer_init, hrtimer_start, hrtimer_cancel.

## Revision 8
- Device data (r7.2 kit): probe mergeable 92% (ideal ratio ~13), but real ratio 1.78. 49% of segments carry PSH, and 3.18 tcp_gro_receive flushes at every PSH, which caps the ratio at ~2.
- pshfix (default 0): on diverted TCP with PSH set and FIN/SYN/RST/URG clear, PSH is cleared before napi_gro_receive and th->check is fixed with csum_replace2 on the 16-bit flag word. Only for CHECKSUM_NONE (GRO checks the whole sum in software) and UNNECESSARY. COMPLETE and PARTIAL are left alone. Counter psh_cleared.
- Linux receivers ignore PSH for delivery: data is queued and readers woken either way, and header prediction masks PSH. GRO still flushes at the end of every NAPI poll.
- CPU time counters: the 32-bit ns sums wrapped every 4.3 s (a negative ns_gro in one device mode). They are now u64 internally, exposed as us_unclone/us_gro/us_restore in units of 1.024 us (constant shift, no division helper).
- The r7.3 fast path was never built; r8 starts from r7.2.
- r8 (final spec): fast path, so with diverting off, probe_only off and nothing queued, xg_rx returns PASS after rx_seen++ with no other work. NAPI weight 128 (3.18 prints a one-time "netif_napi_add() called with weight 128" notice); hold_pkts and poll_budget up to 128; with hold_us the poll takes max(poll_budget, hold_pkts), so a held batch reaches GRO in one poll, sorted by flow.
- Forwarded vs local: no module counter. The kit reads /proc/net/snmp Ip ForwDatagrams and InDelivers per mode (fwd%). Forwarded merged skbs are re-segmented on egress (software GSO if the LAN device lacks TSO); that cost shows in softirq%.

## Revision 10.2

- **Bug (seen in G5 R10Q, QEMU):** writing `ackf=0` after `ackf=1` hung the writer forever. `xg_af_set` held `rtnl_lock` and called `nf_unregister_hook`; in 3.18.31 that ends in `nf_queue_nf_hook_drop()`, which takes `rtnl_lock` again (net/netfilter/nf_queue.c). The hung-task watchdog showed `xg_af_set -> nf_queue_nf_hook_drop -> __mutex_lock_slowpath`.
- **Fix:** unregister the hook without rtnl (parameter writes are already serialized by the kernel's param lock), then take rtnl only to clear the state and flush the waiting ACKs, as the netdevice notifier does. No change to what the hook does.
- **Harness:** the mocks now treat rtnl as a mutex: taking it twice, or calling `nf_unregister_hook` with it held, aborts. The random runs already switch ackf on and off, so the old code fails there.

## Revision 10.2kc

- The check at load is r9kc's kernel check (`xlite_gro_kcheck.h`, `kcheck/README.md`) instead of the build date and the address table. Packet path unchanged.
- List: 128 functions of r9kc plus `dev_queue_xmit_nit.constprop.27`, the reader of `packet_type.id_match` and `.af_packet_priv`.
- Passes on the kernel files of 12.05.05, 12.06.02, 12.06.03 and 12.06.11.
- `precheck.sh` should run before insmod: the module's own check runs only after the kernel has already used its `struct module`.
