# xlite_gro r10.2 and r10.2kc: G0 and G5 report

**Verdict: NOT ready for unattended use on the router.** The new kernel check works and accepts all four firmwares, G0 passes and
no file arrived with a wrong sha256. But mode B (`mg=1`) passed the mode check in only 1 of 3 runs: under 50 parallel downloads the
safety limit (`max_poll_us`) switched the module off in the other two.

All tests ran on GitHub Actions in QEMU (TCG, one vCPU). Nothing was loaded on a router.
QEMU speed and CPU figures are only a hint, not a measurement of the device.

## r10.2kc: kernel check instead of the build date (latest)

| File | sha256 |
|---|---|
| `xlite_gro.ko` (device build, G0 and fast loop agree) | `71ab193a1a57c3aee93cc2803d8a0ed776804c484aa8c4a7ebc4f4a798ddf8f8` |
| `precheck.sh` (run it before insmod) | `4aef81b69525e4d981bf25ac69639937ebff3dc69e55f3887a2d2af1ffb17435` |

The packet path is the same as in r10.2. The check at load is the one of r9kc, unchanged (`xlite_gro_kcheck.h`): kernel release, the code of
each listed function, and the 524 options the headers mention. The build date and fixed addresses no longer matter.

- **List:** r9kc's 128 functions already had every function r10.2 calls. Added one, `dev_queue_xmit_nit.constprop.27`: r10.2 fills
  `packet_type.id_match` and `.af_packet_priv`, and this function reads both. `packet_setsockopt` was not used, its file differs in 12.05.05.
- **Fields:** the two `packet_type` fields and the six `rmnet_data` fields that r10 adds are proven by functions in the list (`fields.py`).
- **12.05.05 sources:** the module built against them is byte for byte the same without debug information.

The check run on the four kernel files supplied by the user (files, not routers):

| Firmware | Kernel date | 129 functions | Options | Exports needed |
|---|---|---|---|---|
| 12.05.05 | Jul 25 2018 | same | same | present |
| 12.06.02 | Oct 10 2018 | same | same | present |
| 12.06.03 | Oct 12 2018 | same | same | present |
| 12.06.11 | Jan 24 2020 | same | same | present |

In QEMU (X10a, and locally on a second kernel with other addresses and another date) the module loads on the same code, and refuses a
changed function, a changed option and another release. 356320 one-bit changes to the listed functions: none unnoticed in instructions
and constants, 179 unnoticed in address words.

### Runs

G0 [51417921570](https://github.com/espesp549-coder/openwrt/actions/runs/51417921570): PASS, text match 99.99%, G4 PASS, table same as in the repository.
G0 again, only to print `precheck.sh`: [51423995110](https://github.com/espesp549-coder/openwrt/actions/runs/51423995110), PASS, same module sha256.
`precheck.sh` accepts the options of the four kernel files and refuses a changed one (run here with dash, not on a router).
Fast loop [51415799972](https://github.com/espesp549-coder/openwrt/actions/runs/51415799972), source `9720f1c`: harness, smoke and R10Q PASS; **20 of 25 full groups PASS, 5 FAIL.**

| FAIL | Why |
|---|---|
| R10MB | module off in rounds 2 and 3 of 50 downloads (`max_poll_us`), and in the last three parts (lease, see below) |
| R10MBx2 | module off in rounds 2 and 3 of 50 downloads (`max_poll_us`) |
| R10MZ | module off by design; `hrtimer: interrupt took 433 us` and `RT throttling` all the same |
| A | test 3: 3.1% slower after the trip than with the module off (limit: not slower) |
| R8 (`mg=0`) | `pshfix=1` ratio 1.45, below 1.57 without it; the module tripped (`max_poll_us`) in this test |

Mode B, three runs (Mbit/s / segments per skb / CPU ms per MB):

| Run | 1 GB | splice proxy | LAN forward | 50 downloads x3 | Result |
|---|---|---|---|---|---|
| MB | 63 / 11.7 / 132 | 20 (module off) | 32 (module off) | 50, 50, 50 | FAIL |
| MBx1 | 94 / 20.3 / 87 | 30 / 4.7 / 272 | 49 / 18.6 / 168 | 50, 50, 50 | PASS |
| MBx2 | 61 / 15.3 / 135 | 20 / 4.4 / 405 | 32 / 12.9 / 257 | 50, 50, 50 | FAIL |
| MZ, module off | 61 / - / 138 | 34 / - / 246 | 51 / - / 163 | 50, 50, 50 | see above |

These jobs ran on different runners, so the rows cannot be compared with each other. A against B in the same boot, one run each:

| Test | A (`mg=0`) | B (`mg=1`) | Speed | CPU per MB |
|---|---|---|---|---|
| R10Q | 68 / 124 | 112 / 75 | +65% | -39% |
| XHOLD, hold 2000 | 84 / 99 | 126 / 66 | +50% | -33% |
| XNOSG, forward | 40 / 205 | 51 / 162 | +28% | -21% |

- **The limit:** the mode tests use the panel's values, so the module goes off after 5 polls in a row of more than 20 ms each.
  (An earlier text here said 5 ms for one poll; that is the module's default, not what the mode tests use.)
- **The lease in R10MB:** each expiry came 15 s after the module was switched on again, and the last renewal was 133 s old at the end. So the
  test's own renewer had stopped. Why it stopped is not known. The lease did what it is for. The panel must notice when its renewer dies.
- No hang and no file with a wrong sha256 in this run.

### Deviations of this round

- Modes C, D, E and the group XGEN (`ackf`) are no longer run, as asked. The fault tests XLAN, XBR, XTOG, FCK, FCOR, FUNP, FALLOC, MEM and XTRIP
  ran in D or E before and now run in B.
- The test kernel has `CONFIG_IKCONFIG(_PROC)=y`, which the check reads. The device kernels have it.
- `KC_EXTRA_FUNCS=page_address` for the test kernel only (HIGHMEM); the device list is without it.
- The old address table (R13) is left in the source for the host harness only.
- The failed groups were not repeated and the limits were not raised.

# Before the kernel check: r10.2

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

## Modes, last round (hang workaround on)

Run [51241210193](https://github.com/espesp549-coder/openwrt/actions/runs/51241210193), same module sha256, guest booted with `norandmaps` (see "The hang"). Pass conditions unchanged.
Each cell: Mbit/s / segments per skb / CPU ms per MB. Runners differ in speed.

| Mode | Result | 1 GB | splice proxy | LAN forward | 50 downloads x3 | Rounds in which the module switched itself off |
|---|---|---|---|---|---|---|
| Z (off) | PASS | 41 / - / 201 | 26 / - / 314 | 36 / - / 233 | 50, 50, 50 | off by design |
| Y (off) | PASS | 43 / - / 192 | 32 / - / 259 | 39 / - / 211 | 50, 50, 50 | off by design |
| A | FAIL | 60 / 10.9 / 139 | 36 / 9.1 / 232 | 46 / 11.5 / 181 | 50, 50, 50 | 2, 3 (`max_poll_us`) |
| A x1 | PASS | 84 / 14.1 / 100 | 47 / 13.4 / 175 | 59 / 12.2 / 140 | 50, 50, 50 | none |
| A x2 | FAIL | 41 / 10.6 / 200 | 22 / 5.1 / 379 | 32 / 11.6 / 257 | 50, 50, 50 | 2, 3 (`max_poll_us`) |
| A x3 | FAIL | 60 / 12.4 / 138 | 31 / 5.3 / 269 | 45 / 11.3 / 185 | 50, 50, 50 | 1, 3 (`max_poll_us`), and kernel lines |
| r8 A | FAIL | 39 / 8.4 / 212 | 19 / 3.7 / 441 | 28 / 8.3 / 295 | 50, 50, 50 | 1, 2, 3 (`max_poll_us`) |
| B | FAIL | 129 / 18.7 / 65 | 45 / 4.9 / 183 | 73 / 18.0 / 114 | 50, 50, 50 | 3 (`max_poll_us`) |
| C | FAIL | 102 / 20.0 / 82 | 53 / 21.8 / 157 | 50 / 13.1 / 166 | 50, 50, 50 | 1, 2 (`max_poll_us`) |
| D | PASS | 49 / 10.9 / 169 | 29 / 10.6 / 288 | 32 / 10.3 / 260 | 50, 50, 50 | none |
| E | FAIL | 72 / 14.7 / 116 | 49 / 27.8 / 170 | 41 / 10.9 / 204 | 50, 50, 50 | none; failed on one `hrtimer` line |

- All downloads matched: 1650 of 1650 in the parallel rounds, 176 of 176 slow ones, and all large files. No hang.
- Group A (tests 0-5, 10, 11), smoke and R10Q PASS. Group A had failed in the previous full run.
- Kernel lines: A x3 has `hrtimer: interrupt took 381 us` and `RT throttling`, both after the trip at 284 s in the same round.
  E has `hrtimer: interrupt took 1.12 ms` at the start of its first 50 downloads, with the module on. The five module-off jobs with
  `norandmaps` have none. One line in one run does not show whether the module plays a part; open.
- B's 129 Mbit/s is one run on one runner. Do not read it as a gain over A by itself.

## Modes, earlier full run

Run [51203943541](https://github.com/espesp549-coder/openwrt/actions/runs/51203943541), without the workaround.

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

## The hang: the time goes into QEMU's own code

At the start of 50 parallel downloads the guest stopped running user programs. Seen 9 times: 6 with r10.2, 3 with r8, all with `mg=0`.

**Measured.** In two hangs (run [51238656784](https://github.com/espesp549-coder/openwrt/actions/runs/51238656784), 3000 samples each, function names from
the matching debug symbols) about 99% of the vCPU thread's time is in QEMU's `notdirty_write` -> `page_collection_lock` and its helpers, and about
0% in guest code. QEMU walks the list of all its translations of a page on each write to that page. A real CPU has no such path, so this
hang cannot happen on the router. The other seven hangs were not profiled; most of them stood at the same guest instruction.

**Inferred, not proven.** ASLR makes QEMU keep a new translation of the same page for each program start, so the list grows; the page is
then reused as the kernel stack of a new thread. `norandmaps` should prevent that.

**Test of that idea** (run [51241210193](https://github.com/espesp549-coder/openwrt/actions/runs/51241210193), each job about 10 minutes of repeated 50-download starts after many program starts):

| Setting | Jobs | Starts | Hang | `RT throttling` |
|---|---|---|---|---|
| module off, ASLR on | 4 | 54 | 0 | 4 of 4 jobs |
| `mg=0`, ASLR on | 1 | 16 | 0 | 1 of 1 |
| module off, `norandmaps` | 3 | 53 | 0 | 0 of 3 |

- It did **not** reproduce the full hang, so the hang itself has still never been seen with the module off or with `mg=1`.
- It does show that the throttling line needs no module, and that it went away with `norandmaps`, which fits the idea.
- With `norandmaps` the five mode A jobs (4 r10.2, 1 r8) did not hang. Before it was 3 of 10, so five clean jobs are support, not proof.

| Earlier hunt run | What was tried | Hangs |
|---|---|---|
| 51215670447 | about 750 starts of 50 downloads alone | 0 |
| 51219041146 | a 600 MB file first | 2 (r10.2 without SLUB debugging, r8) |
| 51230696470 | the same, about 120 starts | 0 |
| 51235042397 | a 1 GB file first; small translation buffer | 2 (r10.2, r8) |
| 51238656784 | a 1 GB file first; many copies of bash | 2 (r10.2) |

Tried and dropped as causes: pauses of the host, a full translation buffer, too little host CPU.

## Other open points

- `max_poll_us` (mode tests: 5 polls in a row over 20 ms) trips under 50 parallel downloads in QEMU, with r8 as well. The trip is safe: traffic goes on without
  merging. The limit was not raised. How often it trips on the router with r10.2 is not known.
- Throttling, stall and `hrtimer` lines appear with r8, r10.2 and with the module off. They stay FAIL in CI.
- The single 47/50 in run 51158549087 (sizes not recorded then) is probably the same connection resets seen since; not proven.
- Test 3 is within its own noise and fails or passes by a few percent.

## Deviations

- Added outside the request: controls Z and Y, r8 built for QEMU as a baseline, repeats, the hang probe.
- Smoke was rerun once in 51158549087. Full groups wait for the build only, not for smoke.
- Runs 51186580451, 51194661167 (MA only) and 51203568895 were cancelled by later pushes.
- G0 prints the module as text in its log, because this session cannot download artifacts.
- Added after the full run: six hunt runs for the hang, host-side profiling of QEMU, and the boot option `norandmaps` for all test groups
  except the hunt groups. It changes the test guest only. The router may use ASLR; the module does not depend on it.
- One hunt job (HAdmx2 in 51238656784) was cancelled by a later push.
- 7 of the 8 allowed fix cycles used. No test was loosened.
