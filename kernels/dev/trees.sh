#!/bin/bash
# trees.sh <out.md>: the same module and the same checked functions, compiled against the other firmwares' sources.
# Those sources are the 12.06.03.00 tree of the cache plus kernels/data/<name>.diff.xz (gpl.sh: include, net/core, net/ipv4, net/rmnet_data,
# net/sched, kernel, mm, lib, arch/arm, ipa, scripts). Configuration: that of 12.06.03.00. In ubuntu:18.04.
set -euo pipefail
O=$1; K=/w/kernels/kcheck; M=/work/xlite_gro; apt-get install -y -qq patch >/dev/null 2>&1
MK="make -s -C $SRC_PATH ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$OUT_PATH LOCALVERSION="
OBJ="net/core/dev.o net/core/skbuff.o net/core/rtnetlink.o net/netfilter/core.o net/ethernet/eth.o net/ipv4/tcp_offload.o net/ipv4/ip_input.o net/ipv4/af_inet.o net/rmnet_data/ kernel/kallsyms.o kernel/time/timer.o kernel/time/hrtimer.o kernel/time/time.o kernel/time/timekeeping.o kernel/params.o kernel/notifier.o kernel/sched/core.o kernel/sched/clock.o kernel/softirq.o kernel/printk/printk.o kernel/panic.o lib/zlib_inflate/ lib/string.o lib/vsprintf.o lib/ratelimit.o lib/kstrtox.o lib/dump_stack.o mm/vmalloc.o mm/swap.o mm/slub.o mm/page_alloc.o fs/splice.o arch/arm/lib/"
rm -rf $M; mkdir -p $M /work/t; cp /w/kernels/out/r9/{xlite_gro.c,xlite_gro_kc.h} $M/; cp $K/xlite_gro_kcheck.h $M/
printf 'obj-m := xlite_gro.o\nccflags-y := -DXG_KC_FILE=\\"xlite_gro_kc.h\\"\n' > $M/Kbuild
one() { # name
	(cd $OUT_PATH; for d in net kernel lib mm fs arch/arm/lib; do find $d -name '*.o' -delete 2>/dev/null; done || true)
	$MK -j"$(nproc)" $OBJ > /work/t/$1.log 2>&1 || { tail -20 /work/t/$1.log; return 1; }
	$MK M=$M clean >/dev/null 2>&1 || true; $MK M=$M modules > /work/t/$1.mod.log 2>&1 || { tail -20 /work/t/$1.mod.log; return 1; }
	mkdir -p /work/t/$1; ${CROSS}strip -g -o /work/t/$1/xlite_gro.ko $M/xlite_gro.ko; (cd $OUT_PATH; find net kernel lib mm fs arch/arm/lib -name '*.o' ! -name 'built-in.o' | cpio -pdm --quiet /work/t/$1/o)
}
{ echo "# Compiled against the other sources (configuration of 12.06.03.00)"; echo; one ref; echo "reference module without debug information: $(sha256sum < /work/t/ref/xlite_gro.ko | cut -c1-16)"
${CROSS}strip -g -o /work/r9.ko /w/kernels/out/r9/xlite_gro.ko; cmp -s /work/t/ref/xlite_gro.ko /work/r9.ko && echo "same bytes as kernels/out/r9/xlite_gro.ko" || echo "NOT the bytes of kernels/out/r9/xlite_gro.ko"
for p in /w/kernels/data/*.diff.xz; do n=$(basename $p .diff.xz); xz -dc $p | awk '/^diff -ruN /{k = $0 !~ / ref\/include\/sound\//} k' > /work/p; # sound is not in the cached tree
	 echo; echo "## $n"
	(cd $SRC_PATH; patch -p1 -s -f --no-backup-if-mismatch < /work/p > /work/p.log 2>&1) && echo "patch applied" || { echo "PATCH NOT CLEAN:"; head -20 /work/p.log; }
	if one $n; then cmp -s /work/t/ref/xlite_gro.ko /work/t/$n/xlite_gro.ko && echo "module: byte for byte the same as against 12.06.03.00" || { echo "module: DIFFERENT, sections and code:"; for x in ref $n; do ${CROSS}strip --strip-unneeded -o /work/t/$x.u /work/t/$x/xlite_gro.ko; for s in .text .init.text .rodata .init.rodata .rodata.str1.1 .data .init.data __param .gnu.linkonce.this_module .modinfo; do ${CROSS}objcopy -O binary --set-section-flags $s=alloc -j $s /work/t/$x.u /work/t/sec; echo "$s $(md5sum < /work/t/sec)"; done > /work/t/$x.sec; ${CROSS}objdump -dr /work/t/$x.u | sed 1,3d > /work/t/$x.dis; done; diff /work/t/ref.sec /work/t/$n.sec && echo "all sections with code and data are the same, only symbol names or order differ"; diff /work/t/ref.dis /work/t/$n.dis | head -30; }; python3 -I $K/tcmp.py ${CROSS}objdump $K/funcs.txt /work/t/ref/o /work/t/$n/o; else echo "DOES NOT COMPILE"; fi
	(cd $SRC_PATH; patch -R -p1 -s -f --no-backup-if-mismatch < /work/p > /work/p.log 2>&1) || echo "patch could not be taken back: later results are not valid"; done; } 2>&1 | tee "$O"
! grep -E "DOES NOT COMPILE|NOT CLEAN|not valid|different: [1-9]|NOT the bytes" "$O"	# red when a source needs a look
