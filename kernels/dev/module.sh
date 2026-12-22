#!/bin/bash
# module.sh <source.c> <out>: the module with the kernel check, built against the 12.06.03.00 tree. In ubuntu:18.04.
set -euo pipefail
SRC=$1; O=$2; K=/w/kernels/kcheck; M=/work/xlite_gro; mkdir -p "$O"; NM=${CROSS}nm
MK="make -C $SRC_PATH ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$OUT_PATH LOCALVERSION= KBUILD_BUILD_USER=ntgrbuild KBUILD_BUILD_HOST=ntgrbc-fwbuild2 M=$M"
rm -rf $M; mkdir -p $M; cp "$SRC" $M/xlite_gro.c; cp $K/xlite_gro_kcheck.h $M/; python3 -I $K/apply_kcheck.py $M/xlite_gro.c
printf 'obj-m := xlite_gro.o\nccflags-y := -Wall -Wextra -DXG_KC_FILE=\\"xlite_gro_kc.h\\"\n' > $M/Kbuild
build() { $MK clean >/dev/null 2>&1 || true; $MK modules > "$O/build.log" 2>&1 || { grep -nE 'error|Error' "$O/build.log" | head -20; exit 5; }; }
# 1st build with a stand-in table, to see what the module calls and which options its headers mention
echo CONFIG_PREEMPT > /work/opt; echo napi_gro_receive > /work/called; G="python3 -I $K/gen_kc.py /w/kernels/ref/ref-12.06.03-ooredoo.bin.gz $K/funcs.txt"; mkdir -p /work/gen
$G /work/opt /work/called $M/xlite_gro_kc.h 0x81 /work/gen; build
tr ' ' '\n' < $M/.xlite_gro.o.cmd | sed -n 's#^include/config/\(.*\)\.h)*$#\1#p' | tr 'a-z/' 'A-Z_' | sed 's/^/CONFIG_/' | sort -u > /work/opt
printf '%s\n' jiffies init_uts_ns init_net kmalloc_caches contig_page_data mem_map __pv_phys_pfn_offset __pv_offset __stack_chk_guard param_ops_int param_ops_ulong param_ops_charp __this_module | sort > /work/data
$NM -u $M/xlite_gro.ko | awk '{print $2}' | sort -u > "$O/nm-u.txt"; comm -23 "$O/nm-u.txt" /work/data > /work/u
# compiler helpers without a check of their own: only called when something is already wrong
grep -vE '^(__stack_chk_fail|__aeabi_unwind_cpp_pr[01])$' /work/u > /work/called
echo "options mentioned by the headers: $(wc -l < /work/opt), functions called: $(wc -l < /work/called)"
sort -u $K/funcs.txt > /work/f; comm -13 /work/f /work/called > /work/more; [ -s /work/more ] && { echo "called but not in funcs.txt:"; cat /work/more; exit 6; }
$G /work/opt /work/called $M/xlite_gro_kc.h 0x81 /work/gen
cp /work/opt "$O/options.txt"; bash $K/mkprecheck.sh /work/opt /work/gen/k.config "$O/precheck.sh"; build; cp $M/xlite_gro.ko $M/xlite_gro_kc.h $M/xlite_gro.c "$O/"; H1=$(sha256sum < $M/xlite_gro.ko); build; H2=$(sha256sum < $M/xlite_gro.ko); [ "$H1" = "$H2" ] || { echo "FAIL: two builds differ"; exit 5; }
FAIL=0; echo "sha256 ${H1%% *}, twice the same"
echo "warnings in the module: $(grep -cE '/?xlite_gro[a-z_]*\.[ch]:[0-9]+:[0-9]+: warning' "$O/build.log" || true)"; grep -E 'xlite_gro[a-z_]*\.[ch]:[0-9]+:[0-9]+: warning' "$O/build.log" && FAIL=1 || true
VM=$(strings -a "$O/xlite_gro.ko" | sed -n 's/^vermagic=//p'); echo "vermagic [$VM]"; [ "${VM% }" = "3.18.31 preempt mod_unload ARMv7 p2v8" ] || FAIL=1
awk '/^== exported/{f=1;next} f && NF==1{print $1}' /w/devinfo.txt | sort -u > /work/exp; N=$(comm -23 "$O/nm-u.txt" /work/exp); [ -z "$N" ] && echo "all symbols are exported by the device" || { echo "FAIL not exported: $N"; FAIL=1; }
$NM "$O/xlite_gro.ko" | grep -E ' (cleanup_module|__exitcall)' && FAIL=1 || echo "no module_exit"
echo "parameters: $(strings -a "$O/xlite_gro.ko" | sed -n 's/^parmtype=\([^:]*\):.*/\1/p' | sort | tr '\n' ' ')"
ls -l "$O/xlite_gro.ko"; ${CROSS}strip -g -o /work/s.ko "$O/xlite_gro.ko"; echo "gzip: $(gzip -9nc "$O/xlite_gro.ko" | wc -c), without debug information: $(stat -c %s /work/s.ko), gzip $(gzip -9nc /work/s.ko | wc -c)"
echo "== the check itself, on the reference Image"; for pv in 0xc0 0x80 0x40; do python3 -I $K/pv.py /work/gen/k.bin /work/gen/k.syms $pv /work/gen/p.bin; /work/gen/kc check /work/gen/p.bin /work/gen/k.syms /work/gen/k.config $pv; done
/work/gen/kc flip /work/gen/k.bin /work/gen/k.syms /work/gen/k.config 0x81 | tail -1
[ $FAIL = 0 ] && echo "MODULE: PASS" || { echo "MODULE: FAIL"; exit 6; }
