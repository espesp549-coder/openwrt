#!/usr/bin/env python3
"""G0 address check: device /proc/kallsyms against the build's System.map.
Pass: every listed symbol matches, and >= 99% of text symbols with a unique name match."""
import sys
LISTED = ["netif_receive_skb", "__netif_receive_skb_core", "napi_gro_receive", "napi_complete",
          "__napi_schedule", "netif_napi_add", "netdev_rx_handler_register", "dev_gro_receive",
          "tcp4_gro_receive", "ip_rcv", "ipa3_handle_rx", "netif_rx", "netif_rx_ni",
          "rmnet_rx_handler", "rmnet_ingress_handler", "__rmnet_deliver_skb", "rmnet_vnd_rx_fixup",
          "dev_get_by_name", "rtnl_lock", "rtnl_unlock", "hrtimer_init", "hrtimer_start_range_ns",
          "hrtimer_try_to_cancel", "init_timer_key", "mod_timer", "del_timer", "preempt_count_add",
          "preempt_count_sub", "__local_bh_enable_ip", "kfree_skb", "__pskb_pull_tail", "skb_dequeue",
          "skb_queue_tail", "kmem_cache_alloc_trace", "__kmalloc", "kfree", "printk", "___ratelimit",
          "ktime_get", "__stack_chk_fail", "napi_gro_flush", "linux_banner", "init_uts_ns"]

def load(path, text_only):
    d, dup = {}, set()
    for line in open(path, errors="replace"):
        p = line.split()
        if len(p) < 3 or len(p) > 4 and not p[3].startswith("["):
            continue
        if len(p) == 4:  # module symbol
            continue
        addr, typ, name = p[0], p[1], p[2]
        if text_only and typ not in "tT":
            continue
        if name in d:
            dup.add(name)
        d[name] = addr.lower()
    for n in dup:
        d.pop(n, None)
    return d

def main():
    dev, build = sys.argv[1], sys.argv[2]
    da, ba = load(dev, False), load(build, False)
    print("# G0 address comparison\n")
    print("| symbol | device | build | match |\n|---|---|---|---|")
    listed_ok = True
    for s in LISTED:
        a, b = da.get(s, "absent"), ba.get(s, "absent")
        ok = a == b and a != "absent"
        listed_ok &= ok
        print(f"| {s} | {a} | {b} | {'yes' if ok else 'NO'} |")
    dt, bt = load(dev, True), load(build, True)
    common = set(dt) & set(bt)
    same = sum(1 for n in common if dt[n] == bt[n])
    only_dev = len(set(dt) - set(bt)); only_build = len(set(bt) - set(dt))
    pct = 100.0 * same / max(1, len(dt))
    print(f"\ntext symbols (unique names): device {len(dt)}, build {len(bt)}, in both {len(common)}, "
          f"same address {same} = **{pct:.2f}%** of the device's; only on device {only_dev}, only in build {only_build}")
    # first divergence, sorted by device address: tells where the layouts part
    firsts = sorted((int(dt[n], 16), n) for n in common if dt[n] != bt[n])[:15]
    if firsts:
        print("\nfirst mismatches by device address:")
        for a, n in firsts:
            print(f"- {n}: device {dt[n]} build {bt[n]}")
    # Function sizes (distance to the next text symbol) do not depend on where a
    # function sits, so they separate the two causes of a FAIL: another compiler
    # changes sizes everywhere; another source changes them only in the
    # functions whose code differs, while everything else keeps its size.
    def sizes(path):
        rows = []
        for line in open(path, errors="replace"):
            p = line.split()
            if len(p) == 3 and p[1] in "tT":
                rows.append((int(p[0], 16), p[2]))
        rows.sort()
        out, seen, dup = {}, set(), set()
        for (a, n), (b, _) in zip(rows, rows[1:]):
            if n in seen:
                dup.add(n)
            seen.add(n)
            out[n] = b - a
        for n in dup:
            out.pop(n, None)
        return out
    ds, bs = sizes(dev), sizes(build)
    both = set(ds) & set(bs)
    same_size = [n for n in both if ds[n] == bs[n]]
    diff_size = sorted(n for n in both if ds[n] != bs[n])
    spct = 100.0 * len(same_size) / max(1, len(both))
    print(f"\nfunction sizes: {len(both)} functions in both, same size {len(same_size)} = **{spct:.2f}%**")
    groups = {}
    for n in diff_size:
        g = n.lstrip("_").split("_")[0]
        groups[g] = groups.get(g, 0) + 1
    if diff_size:
        print("size differences by name prefix (top 25): " + ", ".join(f"{g}={c}" for g, c in sorted(groups.items(), key=lambda x: -x[1])[:25]))
        print("first 40 functions with another size: " + ", ".join(f"{n}({ds[n]}/{bs[n]})" for n in diff_size[:40]))
    if pct < 99.0:
        if spct >= 99.0:
            print("\nreading: sizes almost all equal but addresses moved -> same compiler, some code differs (other source or other config); see the prefixes above")
        else:
            print("\nreading: sizes differ broadly -> most likely another compiler (or other global flags)")
    verdict = listed_ok and pct >= 99.0
    print(f"\n**G0: {'PASS' if verdict else 'FAIL'}** (listed symbols all match: {listed_ok}; text match {pct:.2f}% >= 99%: {pct >= 99.0})")
    sys.exit(0 if verdict else 1)

main()
