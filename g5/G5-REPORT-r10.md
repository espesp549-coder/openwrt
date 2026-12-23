# xlite_gro r10.2: G0 and G5 report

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

## Modes, run 51194661167 (each in its own job, so on different runners)

Z and Y: module loaded but off (Z plain server, Y 3-12 KB writes). B: `mg=1`. C: + `mg_any=1`. D: + `run_due=1`. E: + `ackf=1`.
A and Z/B use the plain server, C-E and Y the 3-12 KB one. Runners differ in speed, so compare across rows with care.
Cells are Mbit/s / segments per skb / CPU ms per MB. Every file in every mode matched its sha256.

| Mode | 1 GB | splice proxy | LAN forward | 50 downloads x3 | Module off during | Verdict and dmesg |
|---|---|---|---|---|---|---|
| Z | 38 / - / 216 | 22 / - / 373 | 34 / - / 240 | 50/50 x3 | (off by design) | PASS, clean |
| Y | 31 / - / 265 | 21 / - / 395 | 26 / - / 319 | 50/50 x3 | (off by design) | FAIL: RT throttling |
| A | stopped after 48 min to start the last full run, which repeats it | | | | | |
| B | 101 / 40.2 / 82 | 40 / 7.7 / 207 | 50 / 18.4 / 166 | 50/50 x3 | part 3 (`max_poll_us` trip) | FAIL: RT throttling |
| C | 92 / 18.7 / 90 | 52 / 28.2 / 160 | 50 / 13.2 / 167 | 50/50 x3 | parts 2 and 3 (`max_poll_us` trip) | FAIL: RT throttling, RCU stall, hrtimer |
| D | 47 / 10.8 / 173 | 27 / 10.5 / 302 | 30 / 10.0 / 272 | 50/50 x3 | none | FAIL: RT throttling, hrtimer |
| E | 70 / 14.6 / 119 | 54 / 28.3 / 154 | 40 / 10.5 / 206 | 50/50 x3 | part 1 (lease expired) | FAIL: RT throttling |

A part that ran with the module off is no evidence for the merge path.

## Open points

- Draft: mode A and the last `[full]` run are not in yet.
- Throttling/stall lines also appear with the module off (Y here, Z and Y in 51188319564), but Z was clean here.
  So the module is not needed for them; whether it makes them more likely is not known.
- `mg_any`, `run_due` and `ackf` showed no steady gain over `mg=1` alone.
