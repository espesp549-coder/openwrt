# G5 report: xlite_gro revision 6 (QEMU, vanilla 3.18.31 ARM, UP, PREEMPT, HZ=100)

## 1. Verdict

**NOT READY for real (diverting) mode. READY FOR DEVICE PROBE in `probe_only` mode only.**

- **Real mode (enabled=1, probe_only=0) is not ready.**
  - In all three test 4 runs with diverting active (50 parallel downloads), the kernel printed a scheduler or timer latency line:
    - r4: `rcu_preempt detected stalls` and `RT throttling`;
    - r6: `hrtimer: interrupt took 5829808 ns`;
    - r6: `RT throttling activated`.
  - The same 50 downloads gave **none** of these lines in 4 control passes: twice with the module not loaded, twice with it loaded and enabled=0 (T4C).
  - So the latency lines appear only while the module diverts. They are not plain TCG load.
  - The no_merge trip does stop the diverting, and data stays intact, but these lines still appear first.
- **probe_only is safe to try on the device.**
  - probe_only counts packets and passes every one untouched. Since r6 it does not copy anything either.
  - It passed every run: test 2, three times, with sha256 matching, `rx_diverted += 0` and no dmesg lines.
  - Every safety feature passed: the fingerprint/uname check (10a), EAGAIN on `insmod enabled=1`, the lease (8), the max_queue and max_poll_us trips (9), no_merge, no module_exit (10), detach and attach under load (12, 13), and toggling (7).
- **Data integrity held throughout.** In every run, every file that arrived complete matched its sha256. The only mismatches came from harness bugs and were 0-byte or truncated files, never full-size files with wrong content (see section 4).

## 2. Results (r6, runs 50771185500 = all groups, 50778322135 = group A again)

| group | test | result | key numbers |
|---|---|---|---|
| A | 0 | PASS | xgro0 down, `generic-receive-offload: on [fixed]` |
| A | 1 | PASS | 1 GB sha256 match, attach=0, rx_seen=0 |
| A | 2 | PASS | sha256 match, rx_diverted+=0, mergeable/eligible=1.000, rx_cloned=all eligible, rx_shared=0, unclone_fail=0 |
| A | 3 | PASS (run 1) / **FAIL** (run 2) | ratio 1.41; trips_nomerge+=1, trip after 2.5 s in both runs. After the trip: 157147 ms vs enabled=0 mean 202804 ms (PASS); 237833 vs 236865 ms (0.4% slower, so FAIL). iperf3 off 41.3 / on 41.6 Mbit/s |
| A | 4 | **FAIL** (both runs) | sha256 50/50 and all curl exits 0. trips_nomerge+=0: run 1 tripped through max_poll_us after 11 s with 3530 diverted; run 2 had RT throttling and then the lease expired. dmesg: hrtimer 5.8 ms (run 1), RT throttling (run 2) |
| A | 5 | PASS | HTTPS 500 MB sha256 match |
| A | 10 | PASS | `rmmod`: Device or resource busy, module still listed |
| A | 11 | **FAIL** | the test 4 lines above |
| B | 6 | PASS | NAT forwarding 1 GB sha256 match, TTL 65 on 50/50 packets |
| B | 8 | PASS | enabled reads 0 after 15500 ms (limit 16000), lease_expired+=1, rx_diverted frozen |
| B | 9 | PASS | trip via max_queue=16, trips+=1, **F5 = 0 ms** (sampled every 10 ms), traffic continues |
| B | F2 | PASS | 20 bursts then enabled=0: dropped_detach+=0 |
| C | 7 | PASS | 4302 toggles in 600 s, 0 write errors, slab 12056→12060 |
| D | 12 | PASS | 100+100 delete/recreate cycles, longest del 202 ms, attach/detach +100/+100, 0 "to become free" |
| E | C2 | PASS (measurement) | busy per Mbit with enabled=1 vs 0: **+5.9% (regression)**. r5 measured −23.6%, so this is within TCG noise |
| X10a | 10a | PASS | all 3 corrupt variants refused with ENOEXEC; dmesg names ip_rcv / napi_gro_receive / the version; xgro0 absent; `insmod enabled=1` gives EAGAIN |
| X13 | 13 | PASS | attach 0→1 when rmnet_data0 is created, rx_diverted 6→3426, sha256 match |
| T4C | control | PASS | 50/50 twice; stall, RT throttling and hrtimer lines = 0 / 0 / 0 in both passes |
| B–X13 | 11 | PASS | no dmesg match in any of these boots |

Phase 1 (run 50745668059): PHASE1 PASS, UTS MATCH PASS, `CONFIG CHECK: PASS`. Guest `uname -a`: `Linux g5 3.18.31 #1 PREEMPT Mon Jan 1 00:00:00 UTC 2024 armv7l`. hello vermagic `3.18.31 preempt mod_unload ARMv7 p2v8`, insmod/rmmod both exit 0. iperf3 92.9 Mbit/s into the root namespace and 66.9 Mbit/s to the LAN. TTL 65 on 20/20 packets.

## 3. Changes (all on main)

| commit | file | why |
|---|---|---|
| 250b792 | g5/kernel/extra.config | multi_v7 turns on Exynos4, which forces HZ=200: turned it off, so HZ=100. Added ENABLE_DEFAULT_TRACERS, which turns on TRACING (without it `kmem_cache_alloc_trace` does not exist and gen_fp fails) |
| 250b792 | g5/scripts/build_kernel.sh | KBUILD_BUILD_VERSION=1, so `uname -v` is always `#1` |
| 250b792 | g5-phase1.yml | pipefail, so a config mismatch now fails the step (it was hidden by `tee`) |
| 250b792 | g5/guest/run.sh, run_p2.sh | `modinfo -F vermagic` instead of `strings` (no binutils in the rootfs) |
| 250b792 | g5/scripts/build_rootfs.sh | G5_MIRRORS override |
| 250b792 | phase 2 (new) | build_xlite.sh, run_p2.sh, p2lib.sh, sample.py, g5-phase2.yml |
| 39c198d | run_p2.sh | X13 starts the servers after rmnet_data0 exists (10.0.0.1 can't be bound earlier) |
| e19617e | run_p2.sh | 10a accepts kmod's "Invalid module format" (same ENOEXEC) |
| 7293d53 | run_p2.sh | test 4 and F2 wait only for their own jobs (a bare `wait` also waited for the lease keeper, which never ends) |
| af6eb41 | dmesg_check.sh, run_p2.sh | stall, RT throttling and hrtimer lines added to the pattern; T4C controls; test 3 note (all approved) |
| 214005d, 13e156e, 11277db | run_p2.sh | test 4 records curl exit, size, NET_RX/ksoftirqd and per-second counters; downloads streamed (50×20 MB filled the 512 MB tmpfs) |
| b630212 | xlite_gro.c, G3-NOTES.md | **r5** from your zip |
| 03e43ad | g5 scripts, g5-phase2.yml | apt retries (DNS failure inside docker); the report fails when no group ran |
| 47b3a51 | xlite_gro.c, G3-NOTES.md | **r6**: `skb_unclone` only for skbs actually queued for GRO. r5 copied every cloned packet even after a trip (rx_cloned +746293 against rx_diverted +6063). Also fixes a probe_only packet queued behind a draining queue reaching GRO still cloned. No new symbols |
| 47b3a51 | run_p2.sh | test 3 baseline = mean of two enabled=0 downloads (before and after) |

## 4. Deviations
- **Tests 8 and 9 run with min_ratio_x10=10.** At 1.0 the no_merge trip can never fire, because gro_delivered ≤ rx_diverted. Otherwise no_merge would pre-empt the lease and max_queue trips these tests measure.
- **Test 3 baseline is now the mean of two enabled=0 downloads.** A single enabled=0 1 GB download varied from 95 s to 256 s between runs in TCG. The rule itself ("not slower") is unchanged and strict, so run 2 FAILs on a 0.4% difference.
- **Test 4's `trips_nomerge >= 1` was not met, and I left it unchanged.** no_merge needs ≥ 2000 packets diverted within one second. In TCG, with 50 TCP flows starting up, the diverted rate stayed far below that: 3530 in 11 s. Run 1 tripped through max_poll_us first; in run 2 the scheduler throttled before any trip. As written, this expectation can't be met under this load in QEMU. I report it rather than loosen it.
- **Harness-caused mismatches, none of them corruption:**
  - r4: 4 downloads came back empty (0 bytes), from load and timeouts.
  - r5: one test 4 run failed when tmpfs filled up, and another failed because `/dev/fd` is missing in the guest (curl exit 23).
  - All of them were 0-byte or truncated files. No full-size file ever had wrong content.
- **Additions outside the brief:** T4C, the stall patterns, the per-second sampler and the r6 module change.
- **Local runs:** skipped after phase 1 at your request. Everything above ran on GitHub Actions.

## 5. Hashes
- r6 source `xlite_gro.c` and G4 build for the device tree (G0 run 50771181283): `G4 static checks: PASS`, reproducible, **`08e261ab714b6f7043e42208473bb00c6f3728df062cd068999bcee4077180e4`**, 0 warnings.
- r6 QEMU test build: good `15f0e5a5…51ead7`, corrupt_ip_rcv `45db71fd…3fbba`, corrupt_napi_gro_receive `800c5952…1eca6`, wrong_version `3ce635a0…9111b7`.
- r5 G4 (for reference): `b66a2787…44aff4`.

## 6. On the real device
**Expectations:**
- On the device, `rmnet` deaggregation hands over skbs from an IPA DMA buffer, with no local TCP sender sharing the core.
- Whether those skbs are cloned decides how much r6 copies when diverting. probe_only reports exactly that (`rx_cloned/probe_eligible`), so measure it before any real-mode trial.
- The QEMU merge ratio (1.4) does **not** predict the device, because sender and receiver share one vCPU here.
- probe_only is the safe first step:
  - it never diverts and never copies;
  - `probe_mergeable/probe_eligible` estimates the achievable merge;
  - `rx_shared` and `rx_cloned` show whether the r4 guard matters on the device.

**First commands (text only; I didn't run them; use the device-built r6 `.ko`, sha256 `08e261ab…`):**
```
sha256sum /tmp/xlite_gro.ko            # must be 08e261ab714b6f7043e42208473bb00c6f3728df062cd068999bcee4077180e4
insmod /tmp/xlite_gro.ko && rm /tmp/xlite_gro.ko     # RAM only; fingerprint refuses any other kernel
P=/sys/module/xlite_gro/parameters
ip link show xgro0; for f in $P/*; do echo "$(basename $f)=$(cat $f)"; done
echo 1 > $P/probe_only                 # count only, never divert
echo 1 > $P/enabled
( while true; do echo 1 > $P/renew; sleep 5; done ) &   # lease keeper
# run a normal SIM download for ~60 s, then:
for f in rx_seen probe_eligible probe_mergeable rx_cloned rx_shared rx_diverted trips; do echo "$f=$(cat $P/$f)"; done
dmesg | tail -20
echo 0 > $P/enabled; kill %1           # stop; never rmmod -f
```
Expected: rx_diverted stays 0, trips stays 0, and dmesg is clean. If any stall or RT throttling line appears even in probe_only mode, stop.
