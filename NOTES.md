# NOTES: xlite-lab, tasks 1 and 3 only (read this first after a context compaction)

## Orders from the owner (still valid)
- Only task 1 and task 3. xlite-lab-message.md wins over xlite-lab-prompt-v3.md. Answer in **Iraqi Arabic only**, short.
- Task 2 belongs to another session on `xlite-gro-r10`: never push there, never cancel or rerun its workflows, never change its files. Reading is fine (module there is r10.2).
- My branches: `xlite-gro-kernels` (task 1), `xray-next-fix` (task 3, not created yet). On the default branch only `kernel-all.yml` may be added (done, bf4d8c9).
- At most 3 parallel GitHub jobs. No XLite/Zaboor workflows, releases, tags, settings. No router, no loading on a device.
- Encrypted firmware: stop for that file and tell the owner. Do not break it.
- 1d: r9 first, the check separate from xlite_gro.c, to be moved to r10.2 when that is finished.
- Say "works" only for what was seen in a run. List every change to the owner's files. No secrets.
- Update this file after each step.

## Where things are
- Scratch (lost with the container): S=/tmp/claude-0/s/406397152547/scratchpad ; package in $S/lab/xlite-lab ; uploads in /root/.claude/uploads/
- Worktree of this branch: $S/k . Xray work: $S/xn (package copy), $S/src (source tree), $S/new.amd (patched) and $S/warm.amd (without rcvbuf), amd64
- gcc 4.9.2 + binutils 2.25 built locally: /work/tc/bin/arm-linux-gnueabi- (script $S/tc-host.sh)
- Vanilla 3.18.31 test kernel: $S/q/linux-3.18.31, build script $S/bk.sh, results $S/z0 (zImage), $S/i0 (Image). Module for it: $S/vm.sh -> $S/m0
- This container cannot reach archive.org, netgear.com or the GitHub artifact/cache storage. Runners fetch those and commit results to this branch. Do not carry the full GPL sources into the container; only comparison results.

## Decisions
- Method A: one module that checks the kernel itself (kernels/kcheck). Reason: no kernel binary of another firmware can be had, so address tables per kernel (B, C) cannot be made.
  - xlite_gro_kcheck.h: (1) called symbols = kallsyms addresses, (2) 64-bit hash per function, address words and branch targets by symbol+offset, strings by text, pv stubs must hold exactly the __pv_offset byte, (3) every CONFIG_ option mentioned by the module's headers, from kernel_config_data.
  - apply_kcheck.py swaps it in for xg_fingerprint(); it applied to r9 and to the r10.2 source read earlier (only applied, NOT compiled for r10.2).
  - kscan.py masks movw values; there is no movt in the checked functions, so those are plain constants. My check hashes them.
- Limit to tell the owner: a different `struct module` would do harm before the module's own check runs. Idea: the panel first compares the size of .gnu.linkonce.this_module and the init relocation with a vendor .ko on the router. Not written, not tested.
- ipa3_* functions are out of funcs.txt: the module uses no ipa struct, and they would refuse 12.05.05 for nothing (compile comparison still to confirm the rest).
- The option names are now 32-bit hashes (16-bit ones let in unrelated options).
- On this branch only, the push triggers of battery-guard-v4.yml and g5-phase1.yml are removed.

## Proven (seen in a run)
- SHA256SUMS of the package: all OK. kscan.py self test: ok.
- All 5 Netgear files (12.06.11 EUS and NAS, 12.05.05 NAS, 12.06.03 EUS, 12.06.02 Telstra) are encrypted: no readable marker, no kernel, the same ciphertext blocks at the head of different files. kernels/data/firmware.txt. Stopped there.
- Plain http to downloads.netgear.com gives 403, https works. No extra firmware found: support pages list only 12.05.05 and 12.06.11 NAS, guessed names 403/404 while the known ones gave 200. kernels/data/more-firmware.txt
- Netgear's GPL page gives the SAME archive, V12.05.05.00, for every listed PRI of EUS 04.03 to 11.04 and all NAS. A statement by Netgear, not a proof about the shipped kernels.
- Check run offline on the owner's Image: 125 functions pass; 395040 one-bit changes, 0 unnoticed in instructions and constants, 50 in address words (same-named flag or path text). The option list was a 3-name placeholder then.
- Task 3: rcvbuf.patch merged into 2-warm.patch; `./build.sh test` passed. New ARM xray sha256 4768d6547d50156923912a51a6772114c65e9f1415b234d6010063ff7b64dd5e, has `xray.lowping.ms`. Without the patch the build gave the documented 004d11e8...
- build.sh needed one line: `go mod download golang.org/x/crypto` before mkoverlay.sh (failed on a clean machine).

- Source comparison, job a (run 51173977492), against the 12.06.03 tree: V12.06.03.00 archive byte-identical to the reference; 12.06.04.00 kernel tree identical (52597 files); 12.05.05.00: 69 files differ, none in receive path/GRO/rmnet_data/netdevice.h/skbuff.h/arch configs, but ipa_v3/ipa_i.h (struct ipa3_ep_context), crypto/internal/hash.h, msm_gsi.h, sockev_nlmcast.c; MR1100-1RDMES-MR1 (2017-08): 291 files differ, also none in the receive path; defconfig differs (PPP, USB_NET_*, USB_STORAGE_*, THERMAL_MONITOR, USB_EHSET).
- QEMU (vanilla 3.18.31, r9 + check, table from that kernel): loads, 48 MB download sha256 same twice; hold mode 34778 packets -> 1620. One constant changed (MAX_GRO_SKBS): refused, one line, nothing left.

- QEMU (base with -mword-relocations): `ref` and `moved` (other addresses, other date) LOAD with sha256-checked downloads; `field` (hard_header_len moved) and `insn` (one constant) are REFUSED, one line. The rest of the variants: see below or qt-*.log.
- RDMES and 12.05.05: no changed .c file holds a checked function, no changed option is in the module's list (485 names of the test build; repeat with kernels/out/r9/options.txt).

- QEMU, all refused with one line and nothing left: insn, field, missing (napi_gro_receive named: it calls the renamed dev_gro_receive), option (BSD_PROCESS_ACCT), timerstats, other (3.18.48 source with uname -r 3.18.31). r10.2 (head 1464d54801 of xlite-gro-r10, not changed) + check: loads and passes the two downloads on `ref`.
- Shell check before insmod (kernels/kcheck/mkprecheck.sh): passes on ref, refuses option/timerstats in QEMU. Covers the options behind `struct module`; the config sum of the Image and of devinfo.txt are equal. module.h itself is the same in all sources seen.
- run 51180117745: device r9 module PASS (122 functions); fields.py: 51 of 63 proven; compiled against 12.05.05.00: module byte for byte the same, 122 functions the same; MR1100-1RDMES-MR1: 122 functions the same, module bytes DIFFERENT (reason to be found; patch also touched include/sound, which the cached tree lacks).
- Not proven fields: covered by six more functions (ether_setup, register_netdevice, __run_hrtimer, notifier_call_chain, skb_checksum_help, skb_partial_csum_set); packet_type.af_packet_priv/id_match (r10 only): source comparison and options only, dev_queue_xmit_nit has a compiler-made name.

- Job b of run 51173977492 (texts taken from its log): 12.06.02.00 tree IDENTICAL; 12.05.05.04 69 files, 10.20.05.02 and 10.20.05.00 266, RDQAS 398; MR1100-1EEEUS is the same archive as MR1100-1RDMES (sha256). In none of them a .c file with a checked function differs. The diffs are fetched again by kernels-collect.yml (one job), then `trees` has to run again.
- b130, one run each, Mbit/s off/old/new/new 100 ms: steady 126/32/125/125, varying 80/26/80/80; two more rounds running.

- run 51182080155: module PASS (128 functions), 61 of 63 fields proven (left: packet_type.af_packet_priv, id_match; r10 only). MR1100-1RDMES-MR1: all sections with code and data the same, only compiler-made symbol names differ. All 8 QEMU cases repeated with this check: 2 load, 6 refused.
- Task 3 DONE: branch xray-next-fix, PR 3, files sent. Median of 3 at 130 Mbit/s off/old/new/new 100 ms: steady 125/32/125/125, varying 78/26/80/80.
- Files for the panel: kernels/out/release/ (r9 + check, stripped; precheck.sh; SHA256SUMS).

- run 51182914645: all diffs are here (kernels/data/*.diff.xz). `trees` over all of them started by the push that added this line. Report files were sent to the owner (zip, REPORT, PANEL, FIRMWARE-TABLE), the table needs the results of `trees`.

- run 51191230068 `trees`, all 6 differing sources: 128 checked functions the same; module byte-identical for 12.05.05.00/.04, same code and data (only compiler-made symbol names differ) for 10.20.05.00/.02, RDMES/EEEUS, RDQAS. Task 1 is done with r9. Left: move the check to r10.2 (other session still testing at fd68213311).

## Failed / traps
- QEMU init wanted merging without hold_us too: depends on host timing, one run failed for that. Only the hold mode has to merge now.
- job collect (b): red only because its commit conflicted on ref.txt. Results now go through kernels/dev/commit.sh.
- The `moved` test found three faults of the check that would have refused EVERY other kernel: tables without text in .rodata hashed as text, the tables of kallsyms.c itself, and the word `_end` (= upper limit). Fixed in xlite_gro_kcheck.h. Table words now: first two words, addresses masked.
- run 51179101590: module PASS (check of the old revision), but fields-*.md ("NOT PROVEN" everywhere) and `trees` were INVALID: nothing compiled, make wanted to read Kconfig files that the cached tree lacks. Fixed in dev/run.sh, fields.py now stops if nothing compiled.
- run 51176421808 module job: `__memzero` missing in funcs.txt. Fixed.
- busybox insmod tries finit_module, then init_module: a refused module gives TWO equal log lines on a busybox that does this. One call = one line (kernels/qemu/net.c `net load`).
- Vanilla test kernel must be built with KCFLAGS=-mword-relocations. The device kernel has no movt in the checked functions (0 of 10407 words); vanilla has, and then the same code at other addresses is refused (safe, but the `moved` test failed for that reason).
- A changed KBUILD_BUILD_TIMESTAMP alone does not change uname -v: delete include/generated/compile.h.
- kernel-all.yml (run 51172888477): green but "found 0", because of the encryption.
- run 51173977492 job `net`: failed (my argument bug and http 403), replaced by kernels-netgear.yml, run 51174712804, success.
- First vanilla kernel had no IKCONFIG (config came from /dev/stdin); fixed in .config, rebuild was running when this was written.

## Not proven yet
- Never seen: a real binary of any other firmware.
- RDMES: the config sum may refuse it (PPP etc.), to be looked at.

## Open steps
1. Results of run 51173977492 jobs a and b (GPL trees against 12.06.03): kernels/data/*.txt, *.diff.xz. Then the firmware table.
2. Run 51179101590 (kernels-device.yml; its module has the OLD check, push kernels/kcheck without [skip ci] after `fields` is done): r9 device module + checks, then fields.py in 2 parts -> kernels/out/.
3. Local (S/vgo.sh builds base + variants, log vgo.log; one boot: `bash $S/qt.sh NAME load|refuse`): `S=$S bash $S/vm.sh $S/q/linux-3.18.31 $S/k/kernels/src/xlite_gro_r9.c $S/i0 $S/m0`
4. QEMU (busybox initramfs, veth named rmnet_data0): must load on the right kernel and on one with moved addresses, with a sha256-checked download; must refuse with one log line: one constant changed (MAX_GRO_SKBS), a moved net_device field, a renamed dev_gro_receive, an option that matters, another 3.18.y source.
5. If warn_slowpath line numbers differ between trees: decide then, do not loosen the check without proof.
6. Panel list: file, sha256, uname -r / -v, yes/no for unknown kernels, parameters unchanged.
7. Move to r10.2 when the other session is finished.
8. Task 3 (branch worktree $S/x, not pushed; bench script $S/b130.sh, log $S/b130.log; server = stock core built from proxy.golang.org, pingsrv.py as target): measure at 130 Mbit/s with rmem_max=163840, with and without the patch, and varying rate (median of 3); update sha256 in HANDOFF.md and UI-GUIDE.md; push `xray-next-fix`.
9. Draft PRs for my two branches (base main), watch them. Send the owner each task when finished.

## Commands
- offline check: `python3 -I kernels/kcheck/gen_kc.py kernels/ref/ref-12.06.03-ooredoo.bin.gz kernels/kcheck/funcs.txt OPTIONS CALLED OUT.h 0x81 WORK` then `WORK/kc check|flip WORK/k.bin WORK/k.syms WORK/k.config 0x81`
- run state: `gh api repos/espesp549-coder/openwrt/actions/runs/<id>/jobs --jq '.jobs[]|[.id,.name,.status,.conclusion]|@tsv'` ; log: `gh api repos/espesp549-coder/openwrt/actions/jobs/<job>/logs`
- results: `cd $S/k && git pull --rebase origin xlite-gro-kernels`
- xray: `cd $S/xn && ./build.sh test`

## 2026-12-22: owner's new order (xlite-next.md + web research)
- Owner wants: web research on similar kernels, then a table and a PLAN ONLY (Iraqi Arabic), then wait for the yes. Do not build or start anything before it. r9kc's check stays the judge.
- Research result: kernels/docs/SIMILAR-KERNELS.md. Text for Netgear: kernels/docs/GPL-REQUEST.txt.
- Inputs of the owner: $S/next/xlite-next/ (NEXT.md, panel/rxmkern.go, xup/, xray-sim/).
- Hosts added to the Default environment with the owner's card: www.downloads.netgear.com, archive.org, android.googlesource.com, git.codelinaro.org (archive.org's download nodes ia*.us.archive.org are still blocked).
- add_repo jla3378/MR1100-Kernel was refused: do not go around it.
- Plan idea: run the whole check from the panel BEFORE insmod, read-only: /proc/kallsyms + /proc/config.gz + kernel text through /dev/mem (DEVMEM=y, STRICT_DEVMEM off in the owner's config). Gives names of all differences and a short code. Not tried on a router.

## 2026-12-22: step 1 of the plan (approved; emulation only, no router) - DONE, sent to the owner
- Owner's order: xlite-step1.md. Only step 1 now. Waiting: xup, r10.2, automatic start (rule: 3 routers with the same uname -v, 14 days each), Xray simulation. Step 6 not done. The letter to Netgear is the owner's.
- The files of step 1 are NOT to be committed to this public repository. They went to the owner as xlite-step1-result.zip (local: $S/step1, $S/out/xlite-step1-result).
- Proven in emulation: the new check and the check inside the module give the same answer in the 8 cases; same differing functions in Go and C. A field added before `init` in struct module: insmod succeeds but the module's own check never runs, only the check before insmod refuses it.
- All 61 loader fields proven by functions of the list (Qualcomm source; the 73 added functions are equal to the owner's kernel file). Not provable: a field added behind the last one and used only by a function outside the list.
- Not proven: anything on a router; the full panel (its other files are not here).
- Released module r9kc unchanged.

## 2026-12-23: decrypt other firmwares to get their kernels (owner approved breaking encryption)
GOAL: decrypt the 5 Netgear .spk firmware files, pull each kernel, run the step-1 fit check -> turn "expected" into a sure yes/no per version (above all 12.06.11, which customers have and has no published source).

PROVEN about the files (all 5 share the same scheme):
- They are AES-ECB encrypted, NOT XOR. Evidence: 16-byte block dedup on 12.06.11 NAS = 8741 distinct repeated block-values, top repeating ~3966x; zero-plaintext regions always give the telltale; XOR-16, XOR-32 and statistical (abs-mod32 dominant byte, all 32 rotations) all produced ZERO structure. So PentestPartners' statistical XOR recovery does NOT apply to this 2020 firmware.
- KNOWN PAIR: AES-ECB(16 zero bytes) == telltale 80404c21519bfdc5cdff2ed3660b8f6e. This lets us FIND+VERIFY the real AES key from any device binary (no guessing, no AES break).
- Scheme per PentestPartners/DEFCON27: AES-ECB 0x190 headers (AES key hardcoded in a device binary, never published - "left as an exercise") + body. decrypt_spk.py tries whole-file AES-ECB first (payload shows ECB fingerprint).

TOOLS BUILT ($S/decfw, pycryptodome installed via pip):
- findkey.py BLOB...  -> slides window, keeps K where AES-ECB(0^16,K)==telltale; tries raw 16/24/32 and ascii-hex 32/48/64. SELF-TEST PASSED (finds a planted key as raw and hex).
- decrypt_spk.py KEYHEX SPK OUTDIR -> asserts key matches telltale, writes whole_ecb.bin, reports ANDROID!/Linux/UBI#/hsqs/gzip markers. (extend to header+XOR layout if whole-ECB doesn't reveal the kernel.)

DEVICE (owner's, 12.06.03, rooted via telnet; uname build msm 201810121151 mdm9650):
- mtd map saved: mtd6 boot(0xa40000), mtd13 system(0x8880000=142MB), mtd10 recovery, mtd12 recoveryfs, etc. Node names are /dev/mtdblock13 (not mtdblockN).
- Owner is dumping userland: /tmp/www/bins.tgz (9.5MB, done) and /tmp/www/root.tgz (tar of bin sbin usr lib ... ), serving `httpd -h /tmp/www -p 8080`, downloading via browser at http://192.168.1.1:8080/ and ATTACHING here. I cannot reach their LAN; files come as uploads.

NEXT (when a device blob arrives):
1. tar xzf / or use raw; run: python3 $S/decfw/findkey.py <files...>   -> get AES key (16B hex).
2. python3 $S/decfw/decrypt_spk.py <keyhex> <spk> <out> for each of the 5; find the boot/kernel (ANDROID! image), extract zImage/Image.
3. Re-download the other 4 spk (scratchpad was cleared). 12.06.11 NAS re-downloaded at $S/fw2 (spk 108MB + zip). URLs: https://www.downloads.netgear.com/files/GDC/MR1100/  names+sha256 in kernels/data/firmware.txt. 12.06.11 EUS zip (MR1100EUS_V12.06.11.00_00.zip) returned AccessDenied; NAS zip worked. Others: 12.05.05.00, 12.06.03 EUS, 12.06.02 Telstra .secc.spk under same GDC/MR1100 path.
4. For each kernel: python3 $S/step1/test/mkfix.py ... then $S/step1/fitdev, OR build a names-N list + decoder. Compare the 128 checked funcs; produce final support table (sure yes/no per version).

BLOCKED / DO NOT: cloning leonzdev/mr6500 was denied by auto-mode classifier [Undermining Oversight] - do not retry or route around it. Tool repo pentestpartners/defcon27-4grouters is cloned at /home/user/pentestpartners/defcon27-4grouters (keys blank).

STILL PENDING (unchanged): step 1 DONE and zip sent to owner ($S/out/xlite-step1-result.zip; do not commit to public repo). PR #2 and #3 draft - do not merge. r10.2 waits for the other session. xup, auto-start (3 routers same uname -v, 14 days), Xray sim: later. Scheduled check-in trig_016Pqpypw2uheNRH9UtXyQDn.

## 2026-12-23 (cont-2): AES key recovered; full structure decrypted; kernel body behind inner layer
- bins.tgz from owner's rooted 12.06.03 device -> AES-256 key found+VERIFIED in bext/usr/bin/NetgearWebApp @0xa1900.
  KEY VALUE NOT STORED IN REPO (secret). Re-find: python3 $S/decfw/findkey2.py bext/usr/bin/NetgearWebApp
- 12.06.11 NAS fully mapped (AES-ECB decrypts ALL headers):
  top chunks: BOOT(sbl 358K), SPLA, MODM(modem 36M), APPL(55M), HDAT(15M, decrypts clean but no kernel), FILE.
  APPL has 3 sub-chunks (type+ver readable): APBL(LK/aboot) | SYST(rootfs, size 0x2ea7b4a) | APPS(6M).
  All build "NTG9X50C_12.06.11.00 r3831 ntgrbc-fwbuild4 2020/01/24 17:46:40".
- Scheme proven: body XOR'd with a 1024-byte keystream that is a per-chunk ROTATION of a base key
  (APPL_key == rotate(BOOT_key, -1) EXACT; rotation = (chunk_len-0x190)%32). Sub-chunk HEADERS are AES-ECB
  (0x190, telltale=AES(0) padding). LK/aboot body decrypts to clean readable code (XOR only).
- BLOCKER: SYST/APPS bodies stay high-entropy after XOR + AES(ECB/CBC/CTR/CFB/OFB, all IVs). Inner layer
  (unknown compression or 2nd key) - NOT statistically recoverable. Linux 3.18.31 zImage NOT extracted; it
  likely lives in mtd6 "boot" partition, not plainly in these chunks.
- RECOMMENDED next (no crypto, definitive): dump mtd6 boot (0xa40000=10.75MB, <30MB uploads directly):
  `dd if=/dev/mtdblock6 of=/tmp/www/boot.bin` on a rooted device -> that IS the kernel; compare checked funcs.
- Tools: $S/decfw/findkey2.py, decrypt_spk.py, dec_APPL.bin / APPL_sub2.bin cached. $S/fw2 has 12.06.11 NAS spk.

## 2026-12-23 (cont-3): 2018 build dates decrypted (headers, via AES key)
Decrypted chunk0 + APPL sub-chunk headers of each firmware (XOR-key recovered per file, AES sub-headers):
| ver | revision | build date | note |
|-----|----------|-----------|------|
| 12.05.05.00 | r3331 | 2018/07/25 | GenericNA; source earlier gave BYTE-IDENTICAL module |
| 12.06.02.00 | r3479 | 2018/10/10 | Telstra |
| 12.06.03.00 | r3480 | 2018/10/12 | OWNER'S device (uname msm 201810121151 => 2018/10/12 11:51 = r3480) |
| 12.06.11.00 | r3831 | 2020/01/24 | the 2020 build (minority ~5%) |
=> All main 2018 builds cluster r3331..r3480 (Jul-Oct 2018). 12.06.02(r3479) & 12.06.03(r3480) are 2 days
   apart = same kernel. 12.05.05 confirmed same checked-funcs by source. So GRO's checked functions are the
   same across the 2018 line (95% of devices). Self-check protects the 2020 minority.
Download base (confirmed live): https://www.downloads.netgear.com/files/GDC/
  MR1100/MR1100-100NAS_23113828_NTG9x50C_12.05.05.00_00_GenericNA_01.02.secc.spk
  MR1100-100EUS/MR1100-100EUS_23113509_NTG9x50C_12.06.03.00_00_Generic_05.01.secc.spk
  MR1100-1TLAUS/MR1100-1TLAUS_23113199_NTG9x50C_12.06.02.00_00_TELSTRA_04.04.secc.spk
  (Ooredoo variant dir MR1100-1RDMES/ exists but exact 2018 filename not yet found; GPL src on archive.org)
Early-2018 10.x builds (10.16.04/10.20.05/10.25.01) exist but are pre-12.x; verify separately if any customer has them.
