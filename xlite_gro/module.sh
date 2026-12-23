#!/bin/bash
# G3/G4: build xlite_gro.ko in the G0-verified tree (same srctree and O= paths
# as the kernel build), then run the G4 static checks. Writes to $OUT/module/.
# usage: module.sh <KDIR (srctree)> <KO (O= dir)> <CROSS prefix> <OUT dir> <devinfo.txt> <Image[.gz] of the device kernel>
set -euo pipefail
KDIR=$1; KO=$2; CROSS=$3; OUT=$4/module; DEVINFO=$5; IMAGE=$6
SRC=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
M=/work/xlite_gro                       # fixed path: it ends up in nothing but the build log
rm -rf "$M"; mkdir -p "$M"; cp "$SRC"/xlite_gro.c "$SRC"/xlite_gro_kcheck.h "$SRC"/Kbuild "$M"/
MK="make -C $KDIR ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$KO LOCALVERSION= KBUILD_BUILD_USER=ntgrbuild KBUILD_BUILD_HOST=ntgrbc-fwbuild2"
echo "== modules_prepare"
$MK modules_prepare > "$OUT/prepare.log" 2>&1 || { tail -30 "$OUT/prepare.log"; echo "G4 FAIL: modules_prepare"; exit 5; }
build() {
  $MK M=$M clean >/dev/null 2>&1 || true
  $MK M=$M modules > "$OUT/build$1.log" 2>&1 || { grep -n -E "error|Error" "$OUT/build$1.log" | head -30; echo "G4 FAIL: module build"; exit 5; }
  sha256sum "$M/xlite_gro.ko" | cut -d' ' -f1
}
echo "== kernel check: table from the device kernel's image"
FAIL=0
bash "$SRC/kcheck/table.sh" "$IMAGE" "$M" "$CROSS" $MK M=$M modules
G=$M/kcgen
for pv in 0xc0 0x80 0x40; do python3 -I "$SRC/kcheck/pv.py" $G/k.bin $G/k.syms $pv $G/p.bin >/dev/null; $G/kc check $G/p.bin $G/k.syms $G/k.config $pv || FAIL=1; done
$G/kc flip $G/k.bin $G/k.syms $G/k.config 0x81 | tail -1 | tee "$OUT/kc-flip.txt"; grep -q 'Not noticed: 0 in instructions' "$OUT/kc-flip.txt" || FAIL=1
bash "$SRC/kcheck/mkprecheck.sh" $G/options.txt $G/k.config "$OUT/precheck.sh"
if [ ! -f "$SRC/xlite_gro_kc.h" ]; then echo "xlite_gro_kc.h is not in the repository yet:"
elif cmp -s "$SRC/xlite_gro_kc.h" "$M/xlite_gro_kc.h"; then echo "table: same as xlite_gro_kc.h in the repository"
else echo "G4 FAIL: xlite_gro_kc.h in the repository is not the table of this source:"; FAIL=1; fi
cmp -s "$SRC/xlite_gro_kc.h" "$M/xlite_gro_kc.h" || { echo KC-BEGIN; gzip -9nc "$M/xlite_gro_kc.h" | base64 -w 200; echo KC-END; }
cp "$M/xlite_gro_kc.h" "$OUT/"; cp $G/options.txt $G/called.txt "$OUT/"
echo "== build (twice, for reproducibility)"
H1=$(build 1); cp "$M/xlite_gro.ko" "$OUT/xlite_gro.ko"; H2=$(build 2)
echo "sha256 build 1: $H1"; echo "sha256 build 2: $H2"
[ "$H1" = "$H2" ] && echo "reproducible: yes" || { echo "G4 FAIL: two builds differ"; exit 5; }
echo "$H1  xlite_gro.ko" > "$OUT/xlite_gro.ko.sha256"
echo "== r10: layout of the rmnet_data structs, copy in xlite_gro.c against the real header"
L=/work/xlite_layout; rm -rf "$L"; mkdir -p "$L"
FIELDS='const unsigned int xg_layout[] __attribute__((used)) = { sizeof(struct rmnet_logical_ep_conf_s), offsetof(struct rmnet_logical_ep_conf_s, refcount), offsetof(struct rmnet_logical_ep_conf_s, rmnet_mode), offsetof(struct rmnet_logical_ep_conf_s, egress_dev), offsetof(struct rmnet_phys_ep_conf_s, muxed_ep), offsetof(struct rmnet_phys_ep_conf_s, ingress_data_format), offsetof(struct rmnet_phys_ep_conf_s, tail_spacing), RMNET_DATA_MAX_LOGICAL_EP, RMNET_EPMODE_VND, RMNET_INGRESS_FIX_ETHERNET, RMNET_INGRESS_FORMAT_MAP, RMNET_INGRESS_FORMAT_DEAGGREGATION, RMNET_INGRESS_FORMAT_DEMUXING, RMNET_INGRESS_FORMAT_MAP_CKSUMV3, RMNET_INGRESS_FORMAT_MAP_CKSUMV4 };'
INC='#include <linux/module.h>\n#include <linux/netdevice.h>\n#include <linux/skbuff.h>\n#include <linux/time.h>\n#include <linux/spinlock.h>\n'
{ printf "$INC"; echo '#include <linux/rmnet_data.h>'; echo '#include "rmnet_data_config.h"'; echo "$FIELDS"; echo 'MODULE_LICENSE("GPL");'; } > "$L/layout_real.c"
{ printf "$INC"; sed -n '/XG_RMNET_BEGIN/,/XG_RMNET_END/p' "$M/xlite_gro.c"; echo "$FIELDS"; echo 'MODULE_LICENSE("GPL");'; } > "$L/layout_copy.c"
printf 'obj-m := layout_real.o layout_copy.o\nccflags-y := -I%s/net/rmnet_data\n' "$KDIR" > "$L/Kbuild"
if $MK M=$L modules > "$OUT/layout.log" 2>&1; then
  for x in real copy; do ${CROSS}objdump -s -j .rodata "$L/layout_$x.o" | sed '1,/^Contents/d' > "$OUT/layout_$x.txt"; done
  if [ -s "$OUT/layout_real.txt" ] && cmp -s "$OUT/layout_real.txt" "$OUT/layout_copy.txt"; then echo "rmnet layout: same"; else echo "G4 FAIL: rmnet layout differs"; paste "$OUT/layout_real.txt" "$OUT/layout_copy.txt"; FAIL=1; fi
else grep -E "error|Error" "$OUT/layout.log" | head; echo "G4 FAIL: layout check did not build"; FAIL=1; fi
echo "== warnings"
grep -E "warning:" "$OUT/build1.log" > "$OUT/warnings-all.txt" || true
grep -E "xlite_gro[a-z_]*\.[ch]:[0-9]+:[0-9]+: warning:" "$OUT/build1.log" > "$OUT/warnings-module.txt" || true
echo "warnings in xlite_gro.c: $(wc -l < "$OUT/warnings-module.txt") (must be 0); in kernel headers: $(( $(wc -l < "$OUT/warnings-all.txt") - $(wc -l < "$OUT/warnings-module.txt") )) (listed in warnings-all.txt)"
[ -s "$OUT/warnings-module.txt" ] && { cat "$OUT/warnings-module.txt"; FAIL=1; }
echo "== vermagic"
VM=$(strings -a "$OUT/xlite_gro.ko" | sed -n 's/^vermagic=//p'); echo "vermagic: $VM"
[ "$VM" = "3.18.31 preempt mod_unload ARMv7 p2v8 " ] || [ "$VM" = "3.18.31 preempt mod_unload ARMv7 p2v8" ] || { echo "G4 FAIL: vermagic"; FAIL=1; }
strings -a "$OUT/xlite_gro.ko" | grep -E "^(license|depends|vermagic|parm|parmtype)=" > "$OUT/modinfo.txt"
grep -q "^license=GPL$" "$OUT/modinfo.txt" || { echo "G4 FAIL: license"; FAIL=1; }
grep -q "^depends=$" "$OUT/modinfo.txt" || { echo "G4 FAIL: depends is not empty"; FAIL=1; }
echo "== no module_exit (R2)"
if ${CROSS}nm "$OUT/xlite_gro.ko" | grep -qE " (cleanup_module|__exitcall)"; then echo "G4 FAIL: exit function present"; FAIL=1; else echo "no cleanup_module: ok"; fi
echo "== nm -u against device exports (R6) and the kernel check (R13)"
${CROSS}nm -u "$OUT/xlite_gro.ko" | awk '{print $2}' | sort -u > "$OUT/nm-u.txt"
awk '/^== exported/{f=1;next} f && NF==1{print $1}' "$DEVINFO" | sort -u > "$OUT/device-exports.txt"
sort -u "$G/called.txt" > "$OUT/fp-functions.txt"	# each one: address and code checked at load
# data objects and compiler-emitted helpers: not callable, so not in the R13 address list
printf '%s\n' jiffies init_uts_ns init_net kmalloc_caches contig_page_data mem_map __pv_phys_pfn_offset __pv_offset __stack_chk_guard __stack_chk_fail param_ops_int param_ops_ulong param_ops_charp __this_module __aeabi_unwind_cpp_pr0 __aeabi_unwind_cpp_pr1 | sort -u > "$OUT/data-allow.txt"
while read s; do
  e=$(grep -qx "$s" "$OUT/device-exports.txt" && echo exported || echo NOT-EXPORTED)
  if grep -qx "$s" "$OUT/fp-functions.txt"; then c=R13-checked; elif grep -qx "$s" "$OUT/data-allow.txt"; then c=data/compiler; else c=UNLISTED; fi
  printf '%-34s %-13s %s\n' "$s" "$e" "$c"
  [ "$e" = exported ] || FAIL=1
  [ "$c" != UNLISTED ] || FAIL=1
done < "$OUT/nm-u.txt" | tee "$OUT/nm-u-check.txt"
grep -qE "NOT-EXPORTED|UNLISTED" "$OUT/nm-u-check.txt" && { echo "G4 FAIL: symbol not exported or not in the R13 list"; FAIL=1; } || true
grep -qx "__local_bh_disable_ip" "$OUT/nm-u.txt" && { echo "G4 FAIL: __local_bh_disable_ip referenced (wrong config)"; FAIL=1; } || true
echo "== source greps"
grep -n "GFP_KERNEL" "$M/xlite_gro.c" | tee "$OUT/grep-gfp.txt"
awk '/^static int __init xg_init/{f=1} f&&/^}/{f=0} /GFP_KERNEL/ && !f && !/^[ \t]*\*/ {print "GFP_KERNEL outside init: " NR; bad=1} END{exit bad}' "$M/xlite_gro.c" || FAIL=1
grep -nE "\b(msleep|ssleep|schedule\(|mutex_lock|wait_event|GFP_KERNEL|vmalloc)\b" "$M/xlite_gro.c" | grep -v -E "^[0-9]+:[ \t]*\*" > "$OUT/grep-sleep.txt" || true
grep -nE "module_exit|rmmod -f" "$M/xlite_gro.c" > "$OUT/grep-exit.txt" || true
echo "== result"
cp "$M/xlite_gro.c" "$M/xlite_gro_kcheck.h" "$M/Kbuild" "$OUT/"
[ $FAIL = 0 ] && echo "G4 static checks: PASS" || { echo "G4 static checks: FAIL"; exit 6; }
