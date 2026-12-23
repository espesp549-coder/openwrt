# xlite_gro r10.2: G0 and G5 report

**Verdict: NOT ready for the router.** G0 passes and every file that arrived complete matched its sha256, but the test system can hang when
50 downloads start at once with the module on, the cause is not known, and the mode checks did not pass.

All tests ran on GitHub Actions in QEMU (TCG, one vCPU). Nothing was loaded on a router.
QEMU speed and CPU figures are only a hint, not a measurement of the device.

## Files

| File | sha256 |
|---|---|
| `xlite_gro.ko` (device build) | `a68ac321e31a3f31c034cab1f5b3714d0d458cf7a238f2884408d763b8da4e85` |
| `xlite_gro/xlite_gro.c` | `3e35543ce8152ad34821891aae258b7bd6325852bb7a037ea3825ecddcade376` |
| `xlite_gro/xlite_gro_fp.h` (unchanged from the package) | `7a14d8f54e05a03bef218e6b816e0b14ab382f5e6bcc0109ecc78188cbbf4c39` |

## G0 / G4: PASS

Run [51199075440](https://github.com/espesp549-coder/openwrt/actions/runs/51199075440): all listed symbols match, text match 99.99%,
two builds give the same sha256, 0 warnings in `xlite_gro.c`, `rmnet layout: same`.
The module has the same sha256 as the fast loop's.

## Change against the r10.1 package

One bug fixed (r10.2, `338e6ae`): writing `ackf` from 1 to 0 deadlocked the system, because `nf_unregister_hook()`
was called with rtnl held and takes rtnl again on 3.18.31. The harness now catches this.

## Comparison with r8 on the same kernel

Run [51194661167](https://github.com/espesp549-coder/openwrt/actions/runs/51194661167), two repetitions each, `mg=0`.

| Test | r10.2 | r8 |
|---|---|---|
| 3 (download after the trip not slower) | PASS, FAIL (2.6% slower) | PASS, PASS |
| 4 (50 downloads) | FAIL, FAIL; sha 50/50, 50/50 | FAIL, FAIL; sha 45/50, 47/50 |
| R8 (PSH) | FAIL, FAIL; sha 50/50, 49/50 | FAIL, FAIL; sha 50/50, 47/50 |

- Every file that did not match had size 0 and curl exit 56 (connection cut). No file had wrong bytes.
- Tests 4 and R8 fail with r8 as well, so these failures are not new in r10.2. Test 3 failed only with r10.2 here;
  r8 missed it by 2.4% in an earlier run, and two runs with the module off differ by up to 88% (138 s and 260 s).
- In one r10.2 R8 run the `hold=200 pshfix=1` part has ratio 1.00 because `max_poll_us` had tripped.

## Last full run, final source

Run [51203943541](https://github.com/espesp549-coder/openwrt/actions/runs/51203943541), same module sha256. Harness, G4, smoke and Q passed.

- **21 of 29 groups PASS:** B, C, D, E, X10a, X13, T4C, R7, R8, XLAN, XBR, XNOSG, XHOLD, XTOG, FCK, FCOR, FUNP, FALLOC, XTRIP, XGEN, MEM.
- **8 FAIL:** A and the mode groups MZ, MY, MA, MB, MC, MD, ME.
- 8 extra jobs repeated mode A, 4 with r10.2 and 4 with r8. All 8 FAIL.

Group A: test 3 is 1.6% slower than with the module off (limit: not slower). In test 4 the lease expired before the
traffic, so nothing was diverted; sha 50/50.

## Modes

Z and Y: module loaded but off. A: `mg=0` (the r9 path). B: `mg=1`. C: + `mg_any=1`. D: + `run_due=1`. E: + `ackf=1`.
A, B, Z use the plain server; C, D, E, Y the one that writes 3-12 KB, so compare only inside those two sets.
Each cell: Mbit/s / segments per skb / CPU ms per MB. Runners differ in speed.

| Mode | 1 GB | splice proxy | LAN forward | 50 downloads x3 | Rounds with the module switched off |
|---|---|---|---|---|---|
| Z | 55 / - / 151 | 29 / - / 283 | 42 / - / 196 | 50, 50, 50 | off by design |
| A | 58 / 11.8 / 144 | 29 / 5.2 / 281 | 43 / 11.1 / 195 | 50, 50, 50 | 1 (lease), 3 (`max_poll_us`) |
| A x1 | 77 / 15.1 / 108 | 46 / 17.4 / 180 | 59 / 12.6 / 142 | 50, 50, 50 | 2 (`max_poll_us`) |
| A x2 | 42 / 10.3 / 197 | 21 / 4.3 / 396 | 28 / 9.4 / 291 | 50, 50, 50 | 1, 2, 3 (`max_poll_us`) |
| A x3 | hung at the first 50 downloads | | | | |
| A x4 | 47 / 15.1 / 177 | 24 / 4.6 / 349 | 35 / 14.3 / 234 | 50, 50, 50 | 1, 2, 3 (`max_poll_us`) |
| r8 x1 | 42 / 17.2 / 199 | 19 / 3.8 / 433 | 26 / 7.7 / 313 | 50, 50, 50 | 1, 2, 3 (`max_poll_us`) |
| r8 x2 | 65 / 27.4 / 128 | 28 / 4.3 / 294 | 42 / 7.3 / 198 | 37, 50, 50 (hung for about 18 min in round 1) | 1 (lease) |
| r8 x3 | 76 / 10.0 / 110 | 49 / 14.9 / 171 | 54 / 10.3 / 155 | 50, 50, 50 | none |
| r8 x4 | 38 / 8.7 / 217 | 19 / 3.9 / 430 | 28 / 8.2 / 297 | 50, 50, 50 | 1, 2, 3 (`max_poll_us`) |
| B | 92 / 21.5 / 91 | 52 / 27.3 / 160 | 52 / 17.1 / 159 | 50, 50, 50 | 1 (lease), 2 (`max_poll_us`) |
| Y | 54 / - / 153 | 41 / - / 205 | 51 / - / 163 | 50, 50, 50 | off by design |
| C | 68 / 12.4 / 122 | 42 / 14.8 / 196 | 41 / 11.0 / 204 | 50, 50, 50 | 1 (lease), 3 (`max_poll_us`) |
| D | 45 / 10.1 / 186 | 24 / 9.0 / 339 | 28 / 9.3 / 291 | 50, 50, 50 | 2 (`max_poll_us`) |
| E | 48 / 10.5 / 174 | 27 / 10.5 / 307 | 30 / 9.4 / 274 | 50, 50, 50 | 1 (lease) |

- The 16 slow downloads matched 16/16 in every run that finished.
- The 13 misses in r8 x2 (during the hang): 11 have 0 bytes and "connection reset", 1 has 0 bytes and "no data for 300 s",
  and 1 stopped at 2198400 of 20971520 bytes with "no data for 300 s". The bytes of that partial file were not checked.
- Trips and the lease did their job: the module switched itself off. But a round that ran with it off is no evidence for the merge path.
- Gain: B did 1 GB at 71, 95, 101 and 92 Mbit/s over four runs, A at 41 to 77, Z at 38 and 55 in the last two runs.
  `mg_any`, `run_due` and `ackf` show no gain; D and E were slower than Y (module off) in this run.
- `af_*` counters: E in run 51194661167: LAN forward 138512 ACKs seen, 109604 dropped, 28908 sent; splice 108111 / 95051 / 13060.
- `mg_badsum`, `mg_nomem`, `mg_unsup` stayed 0 in the 51194661167 mode runs.

## The hang (open)

At the start of 50 parallel downloads the guest stops running user programs. One vCPU loops in softirq.

| Setting | Hung |
|---|---|
| r10.2, `mg=0` | 2 of 6 runs (51194661167 MA, 51203943541 MAx3), did not recover |
| r8, same settings | 1 of 4 runs, recovered after about 18 min |
| r10.2, `mg=1` (B-E) | 0 of 8 runs |
| module off (Z, Y) | 0 of 4 runs |

- Not new in r10.2: r8 does it too, at the same place.
- `hang_probe.py` took 30 vCPU samples in each of the two probed hangs. None shows an `xlite_gro` address. They show the TCP
  zero-window probe timer, SLUB debugging, timer interrupts and `fake_rmnet` (test only).
- It went on after the lease had expired and diverting had stopped.
- Not proven: that the module plays no part. It was never seen with the module off, but 4 runs are too few to say.
- The test kernel is much slower than a normal one (TCG, SLUB debugging on every allocation, sender and receiver on one vCPU).

## Other open points

- Throttling, stall and `hrtimer` lines appear with r8, r10.2 and with the module off. They stay FAIL in CI.
- The single 47/50 in run 51158549087 (sizes not recorded then) is probably the same connection resets seen since; not proven.
- Test 3 is within its own noise and fails or passes by a few percent.

## Deviations

- Added outside the request: controls Z and Y, r8 built for QEMU as a baseline, repeats, the hang probe.
- Smoke was rerun once in 51158549087. Full groups wait for the build only, not for smoke.
- Runs 51186580451, 51194661167 (MA only) and 51203568895 were cancelled by later pushes.
- G0 prints the module as text in its log, because this session cannot download artifacts.
- 7 of the 8 allowed fix cycles used. No test was loosened.
