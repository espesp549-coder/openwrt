# G5 report: xlite_gro revision 8 (commit a3625eb)

## Verdict
**READY for the r8 device kit run.**
- **Gate:** G4 passes, every sha256 matched, and no checksum errors appeared.
- **pshfix + hold:** in QEMU this pair lifts the merge ratio past the PSH cap (1.69 → 4.47 with PSH on 51-59% of segments).
- **Open in QEMU:**
  - R7a dmesg (intermittent);
  - R7b ping p99 (it flips between hold off and hold on from run to run);
  - test 3 (2.4% slower in the gate, it passed in the quick run).

## Gate (run 50881462372) + quick runs
| group / test | result | key numbers |
|---|---|---|
| G0 / G4 | PASS / PASS | 99.99%; reproducible device ko `ebfb3a26…6321` |
| A: 0, 1, 2, 5, 10 | PASS | all sha256 match |
| A: 4 | **PASS (first time)** | trips_nomerge +1, 50/50, no stall lines |
| A: 11 | **PASS (first time)** | whole-boot dmesg clean |
| A: 3 | FAIL in the gate, PASS in quick | after the trip: 163.1 s vs 159.2 s with enabled=0 (gate, +2.4%); 140 s vs 221 s (quick) |
| B, C, D, E, X10a, X13, T4C | PASS | |
| R8 pshfix (PSH on ~every 2nd segment) | PASS (twice) | ratio hold0: 1.12 → 1.41, hold200: 1.69 → 4.47 (quick: 1.84 → 3.67); psh_cleared ~200k; InCsumErrors +0, InHdrErrors +0; 50/50 |
| R7a idfix | FAIL (dmesg only) | ratio 1.00 → 1.42, 50/50, InHdrErrors +0; RT throttling 456 s and an rcu stall 500 s, 70-113 s after the no_merge trip (386 s) |
| R7b hold200 | FAIL (ping only) | ratio 1.46 → 4.14; sha 16/16 + 24/24; p99 under load: off 1.16 ms, on 95.8 ms (the previous run: off 93.8, on 1.3); idle: off 26.0 ms, on 1.17 ms |
| R7c | PASS | 50/50, clean trip |

Notes:
- **R7a's stall lines appeared while the module did no work per packet.** After the trip, the r8 fast path returns PASS right after rx_seen++, with nothing queued and no hold timer armed. The R7AC controls (no module, enabled=0) were clean in their one run. So by the agreed rule the cause is still not proven to be the environment.
- **R7b's p99** is the worst of 60 pings in a single-vCPU guest. A ~95 ms outlier lands in either mode from run to run.

## Changes in r8
| commit | what |
|---|---|
| c7cbb61 | pshfix (after the skb has a private head and the header pull; CHECKSUM_NONE/UNNECESSARY only; csum_replace2 on the flag word; psh_cleared); CPU time sums kept in u64, exposed as us_* (the 32-bit ns counters wrapped every 4.3 s: the negative ns_gro); R8 test; kit awk without `>` in printf |
| 2f27c8e | fast path; NAPI weight 128 (one-time "netif_napi_add() called with weight 128 on device xgro0"); hold_pkts/poll_budget up to 128; a held batch fed in one poll; A34 group; kit with 7 modes, fwd%, best-mode mark, the "keep a download running" line, refuses without SHA256SUMS |
| a3625eb | the sort mask's initializer compiled to memset (not in R13; G4 failed): zeroed by hand |

## Deviations
- **R8 PSH pattern:** the sender sets PSH on data segments whose seq has bit 11 set (tc pedit + csum tcp). That gives a measured 48-59% PSH, close to the device's 49%.
- **No forwarding counter in the module:** the kit reads Ip ForwDatagrams/InDelivers per mode (fwd%) instead.
- **InCsumErrors location:** on 3.18 it is on the Tcp: line of /proc/net/snmp, not in TcpExt.
- **Phase 2 report job:** it still says "no group results" (a bug in that job). The results above come from the per-group job logs.

## Kit
- Artifact: https://github.com/espesp549-coder/openwrt/actions/runs/50887437025/artifacts/17475241652 (also under release/r8-kit/)
- Zip sha256: d66ba8bc1646135cd24a396a323d868faa0e201b092d2bcc3fb917d12dccad5f
- Run: copy xlite_gro.ko, run.sh and SHA256SUMS to /tmp, then `sh /tmp/run.sh [URL]`. Keep a download running for all 7 modes (7 min); the best mode is marked `*`.
- Expectation: with pshfix, the PSH cap (~2) is gone. Batches of 17+ held to 32-128 should let the ratio approach the probe's ideal (13). The fwd% and softirq% columns show what re-segmentation on the way to the LAN costs.
