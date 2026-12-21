# G5 report: xlite_gro revision 7 (final source r7.2)

## 1. Verdict
**NOT READY for real (diverting) mode by default; READY for the r7 device comparison kit** (probe first, then real modes with auto stop, 60 s each).
- Every sha256 that should match did. No file ever arrived with real bytes and wrong content.
- **New features pass their own tests:** idfix, hold-and-sort and poll shaping all pass R7a, R7b and R7c, and the controls group R7AC passes.
- **Open module issue:** `RT throttling` and `rcu_preempt detected stalls` lines appear in QEMU only while enabled=1:
  - test 4 every run;
  - R7a in 2 of 4 runs, both times after the no_merge trip had stopped diverting.
- **The controls don't explain them:** the same load with the module absent or loaded with enabled=0 showed 0 lines. By the agreed rule this is a module issue, not an environment limit.
- **The safety stop worked:** the lease expired and diverting stopped. No crash, no data loss.
- **Test 3 is unchanged from r6:** after the trip, the download was 14% slower than with enabled=0.

## 2. Results (r7.2 = commit 51d200d; harness db11db2 + R7AC)
| group / test | result | key numbers |
|---|---|---|
| G0 | PASS | text match 99.99% |
| G4 static | PASS | all `nm -u` symbols exported and R13-checked (local_clock, hrtimer_init/start/cancel added) |
| A: 0, 1, 2, 5, 10 | PASS | big1g/big500m sha256 match; 10: no exit function (rmmod busy) |
| A: 3 | FAIL (as r6) | trip in 2.6 s; after the trip 189 s vs 166 s with enabled=0 |
| A: 4 | FAIL (as r6) | 50/50 sha256; RT throttling at 1317 s, lease expired 1339 s (safe stop), rcu stall at 1343 s; trips_nomerge 0 |
| A: 11 | FAIL | the same test 4 lines |
| B, C, D, E, X10a, X13, T4C | PASS | run on r7.1; the r7.2 change only touched the hold path, which is off by default |
| R7a idfix | PASS (2 of 4 runs FAIL on dmesg only) | ratio 1.00 → 1.44 / 1.62; idfix_rewritten 367995; InHdrErrors +0; sha 50/50 |
| R7b hold 200 + sort, 8 flows | PASS | ratio 1.47 → 3.14; sha 16/16 + 16/16 (exactly 20971520 bytes, rc=0); ping p99 under load 93.8 → 1.3 ms; idle 18.6 → 1.25 ms; flows_max 8 |
| R7c overrun_n=3 | PASS | sha 50/50, trips +1 clean, no stall lines |
| R7AC controls | PASS | no module: 0/0/0 stall/throttle/hrtimer; loaded enabled=0: 0/0/0; R7a in the same boot: 0 lines, ratio 1.62 |

## 3. Changes
| commit | file(s) | why |
|---|---|---|
| 6d71dc1 | xlite_gro.c, fp.h, gen_fp.py, G3-NOTES.md | r7: P1 counters, P2 idfix, P3 hold-and-sort, P4 poll_budget/poll_overrun_n; 4 new R13 symbols |
| 6d71dc1 | extra.config, run_p2.sh, p2lib.sh, g5-phase2.yml, g5-probe-kit.yml, release/r7-kit/run.sh | tc pedit for R7a (test kernel only); R7 tests; DMESG_OK_IF_TRIP for R7c; kit workflow takes a kit folder |
| e634086 | xlite_gro.c, run.sh | skb layout counters head_frag1/0, pay_linear/paged, truesize_sum (diagnostic only, requested); kit table column |
| c318357 | xlite_gro.c (r7.1) | flow-table hash bug: only constant bits reached the slot index, so all flows shared one slot (flows_max=1, slot_collision huge, idfix reset on every packet, sort did nothing). Fixed with jhash_3words (inline, no symbol) |
| 51d200d | xlite_gro.c (r7.2) | sort mask was u64: the shifts pulled in __aeabi_llsl/llsr, which G4 rejected. Now two u32 words |
| db11db2 | run_p2.sh | R7b bug: `local want=$(..) ok=$(grep $want ..)` expands before assigning, so want was empty and every download counted as failed. All downloads were correct (sha, size, rc logged) |
| (next) | run_p2.sh | R7AC control group (requested) |

## 4. Deviations
- **R7a ID randomisation:** a constant sender IP ID (tc pedit set 0x1234 + csum iph) stands in for random IDs. Every packet is then id_fixed, which is the worst case for GRO.
- **R7a and R7b measuring:** they run with min_ratio_x10=10, so no_merge doesn't stop the measurement.
- **r7.2 rerun scope:** only R7 and A, because the change is confined to the hold path, which is off by default.
- **Probe accounting:** it is stricter than r6. A repeated IP ID now counts as not mergeable.
- **Phase 2 "report" job:** it shows FAIL for single-group dispatches ("no group results"). That's a report-job bug; the job logs carry the PHASE2 lines, which say PASS.

## 5. Hashes
- Device module r7.2: `4b1b6722430af03b0c020ecb0b4d257e2df5dcb564e169c94884d5f83f15eb37` (built twice, reproducible).
- Kit zip `xlite-gro-r7-kit.zip`: `d58c78e1d528f85dd6cc5b0c92ccc7375095ed21ba19bcea65d5c947f7c295db`, artifact https://github.com/espesp549-coder/openwrt/actions/runs/50868248597/artifacts/17467008151, committed under release/r7-kit/

## 6. On the device
- **idfix:** helps only if the carrier changes IP IDs. The r6 probe found 39% mergeable; the new reason counters will show whether id_jump or id_fixed dominate.
- **hold200:** turns many small rmnet batches into fewer larger ones. In QEMU it doubled the ratio and cut ping p99.
- **Watch:** the stall/throttling lines. run.sh records them per mode, and the lease stops diverting if user space is starved.
- **Run:** copy the kit to /tmp, then `sh /tmp/run.sh http://<local server>/file`. It refuses if a crash marker from a previous run exists (in /data, /cache or /usrdata), and prints one comparison table.
