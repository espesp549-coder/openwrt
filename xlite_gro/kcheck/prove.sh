#!/bin/bash
# prove.sh <diff of the 12.05.05.00 sources, .xz> <out dir>: in ubuntu:18.04 with the device tree unpacked; needs SRC_PATH, OUT_PATH, CROSS.
#  1. the struct fields r10 uses beyond r9: is the place of each one shown by a function in funcs.txt?
#  2. r10 against the 12.05.05.00 sources: the same module, and the same code in the checked functions of dev.c and rmnet_data?
# (12.06.02.00 needs no run: its kernel tree is identical to 12.06.03.00, 52597 files.)
set -euo pipefail
D=$1; O=$2; K=$(cd "$(dirname "$0")" && pwd); mkdir -p "$O"; export OBJDUMP=${CROSS}objdump
export OBJS="net/core/dev.o net/core/skbuff.o net/rmnet_data/rmnet_data_handlers.o net/rmnet_data/rmnet_map_data.o net/rmnet_data/rmnet_data_vnd.o net/rmnet_data/rmnet_data_config.o"
MK="make -s -C $SRC_PATH ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc O=$OUT_PATH LOCALVERSION= -j$(nproc)"
P=/work/prove; rm -rf $P; mkdir -p $P/k $P/m; cp "$K"/fields.py "$K"/ocmp.py $P/k/; grep -E '^(rmnet_|packet_type )' "$K/fields.txt" > $P/k/fields.txt
python3 -I $P/k/fields.py "$SRC_PATH" "$OUT_PATH" "$K/funcs.txt" "$O/fields-r10.md" -- $MK
cp "$K"/../{xlite_gro.c,xlite_gro_kcheck.h,Kbuild} $P/m/; cp "$3" $P/m/xlite_gro_kc.h
mod() { $MK M=$P/m clean >/dev/null 2>&1 || true; $MK M=$P/m modules > $P/$1.log 2>&1 || { tail -5 $P/$1.log; exit 5; }; ${CROSS}strip -g -o $P/$1.ko $P/m/xlite_gro.ko; mkdir -p $P/$1; (cd "$OUT_PATH"; cp --parents $OBJS $P/$1/); }
$MK $OBJS >/dev/null 2>&1; mod ref
xz -dc "$D" | awk '/^diff -ruN /{k = $0 ~ / ref\/(include|net|kernel|lib)\//} k' > $P/d; (cd "$SRC_PATH"; patch -p1 -s -f --no-backup-if-mismatch < $P/d)
$MK $OBJS >/dev/null 2>&1; mod v120505
cmp $P/ref.ko $P/v120505.ko && echo "12.05.05.00: module without debug information is byte for byte the same"
python3 -I - $P "$K/funcs.txt" $OBJS <<'X' | tee "$O/v120505.txt"
import sys, os
P, F = sys.argv[1:3]; sys.path.insert(0, P + '/k'); import ocmp
a, b = (ocmp.table(os.environ['OBJDUMP'], ['%s/%s/%s' % (P, x, o) for o in sys.argv[3:]]) for x in ('ref', 'v120505'))
w = [f for f in open(F).read().split() if f in a]; d = [f for f in w if a[f] != b.get(f)]
print('12.05.05.00: checked functions in these files: %d, different: %d %s, dev_queue_xmit_nit.constprop.27 %s' % (len(w), len(d), d, 'compared' if 'dev_queue_xmit_nit.constprop.27' in w else 'NOT THERE'))
sys.exit(bool(d) or 'dev_queue_xmit_nit.constprop.27' not in w)
X
! grep -q 'NOT PROVEN' "$O/fields-r10.md" && echo "PROVE: PASS" || { echo "PROVE: FAIL"; exit 6; }
