# xlite_gro revision 7: final summary

**Verdict: not ready to turn real mode on by default; ready for the r7 device comparison kit.** Every sha256 that should match did, and no file ever arrived full-size with wrong content.

The open problem is `RT throttling` and `rcu_preempt detected stalls` lines in dmesg in QEMU:
- They appear only while `enabled=1`: in test 4 every run, and in R7a in 2 of 4 runs.
- The control showed none, with the module absent or loaded with `enabled=0`. By the agreed rule that makes it a module issue, not a QEMU limit.
- When it happens, the safety stop works: the lease expires and diverting stops. No crash, no lost data.

| group / test | result | key numbers |
|---|---|---|
| G0 / G4 | PASS / PASS | 99.99% match; the 4 new symbols are exported and in the R13 check |
| A: 0, 1, 2, 5, 10 | PASS | all sha256 match |
| A: 3 | FAIL, same as r6 | trip after 2.6 s; download after the trip 189 s vs 166 s with enabled=0 |
| A: 4 and 11 | FAIL, same as r6 | 50/50 sha256; RT throttling, then the lease expired (safe stop), then an RCU stall |
| B, C, D, E, X10a, X13, T4C | PASS | |
| R7a idfix | PASS (2 of 4 runs failed only on dmesg) | ratio 1.00 → 1.44 / 1.62; 367,995 IDs rewritten; InHdrErrors +0; 50/50 |
| R7b hold 200 + sort, 8 flows | PASS | ratio 1.47 → 3.14; 16/16 + 16/16 sha256; ping p99 under load 93.8 → 1.3 ms, with no load 18.6 → 1.25 ms |
| R7c overrun_n=3 | PASS | 50/50 sha256; one clean trip, no stall lines |
| R7AC controls | PASS | stall / throttling / hrtimer lines: 0/0/0 with no module, 0/0/0 with enabled=0, 0 in R7a in the same boot |

## Problems found and fixed (3 of 5 fix cycles)
- **r7.1, flow-table hash (module bug):** every flow landed in the same slot, so all flow-based features were silently degraded. Switched to jhash_3words (compiled into the module, no new kernel symbol).
- **r7.2, G4 failure:** the sort code's 64-bit shifts pulled in __aeabi_llsl / __aeabi_llsr, which aren't in the R13 list. It now uses two 32-bit words.
- **R7b test script bug:** the expected hash was empty when compared, so every download counted as failed. The log proves every file was the correct hash at 20971520 bytes with exit 0.
- **skb layout counters** (head_frag, linear vs paged, truesize): added in cycle 1 and shown in the run.sh table.

## Deviations
- R7a uses a constant IP ID (0x1234) on the sender instead of random IDs: the worst case for GRO.
- r7.2 retest covered only groups R7 and A; the change only touched the hold path (off by default), and the other groups passed on r7.1.
- Probe accounting is stricter than r6: a repeated IP ID now counts as not mergeable.
- The phase 2 "report" job shows FAIL when only some groups are dispatched ("no group results"); the group results in the job logs are PASS.

## Kit and hashes
- Kit: https://github.com/espesp549-coder/openwrt/actions/runs/50868248597/artifacts/17467008151 (also under release/r7-kit/)
- Zip sha256: d58c78e1d528f85dd6cc5b0c92ccc7375095ed21ba19bcea65d5c947f7c295db
- Module r7.2 sha256: 4b1b6722430af03b0c020ecb0b4d257e2df5dcb564e169c94884d5f83f15eb37 (built twice, identical)
- On the device: copy the files to /tmp, then `sh /tmp/run.sh http://<local server>/file`. Five modes, 60 s each, auto stop, one comparison table. Not run.

Full report: g5/G5-REPORT-r7.md
