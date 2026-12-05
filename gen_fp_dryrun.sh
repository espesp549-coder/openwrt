#!/bin/bash
# Phase 1 only: checks that gen_fp.py finds every symbol in the test System.map.
# Generates headers only. Builds nothing from xlite_gro.c and loads nothing (brief rule 2).
set -uo pipefail
SRC=$1; OUT=/w/out/genfp; mkdir -p "$OUT"
VER=$(sed -n 's/.*UTS_VERSION "\(.*\)"/\1/p' /w/out/kernel/uts_version.txt)
echo "uname -v expected: [$VER]" | tee "$OUT/log.txt"
python3 -I "$SRC/gen_fp.py" /w/out/kernel/System.map 3.18.31 "$VER" "$OUT/xlite_gro_fp_qemu.h" 2>&1 | tee -a "$OUT/log.txt"
echo "exit=${PIPESTATUS[0]}" | tee -a "$OUT/log.txt"
echo "== presence/uniqueness in System.map (types tTwW)" | tee -a "$OUT/log.txt"
python3 -I - "$SRC/gen_fp.py" /w/out/kernel/System.map <<'PY' | tee -a "$OUT/log.txt"
import sys,re,collections
src=open(sys.argv[1]).read()
names=re.search(r'EXPORTED = """(.*?)"""',src,re.S).group(1).split()+eval(re.search(r'STATIC = (\[.*?\])',src).group(1))
c=collections.Counter(p[2] for p in (l.split() for l in open(sys.argv[2])) if len(p)==3 and p[1] in "tTwW")
bad=0
for n in names:
    s="OK" if c[n]==1 else ("MISSING" if c[n]==0 else "DUP x%d"%c[n]); bad|=s!="OK"
    print("%-32s %s"%(n,s))
print("GENFP SYMBOLS: "+("FAIL" if bad else "PASS")+" (%d names)"%len(names))
PY
for s in ip_rcv napi_gro_receive; do
  python3 -I "$SRC/gen_fp.py" /w/out/kernel/System.map 3.18.31 "$VER" "$OUT/fp_corrupt_$s.h" --corrupt $s >>"$OUT/log.txt" 2>&1; echo "corrupt $s exit=$?" | tee -a "$OUT/log.txt"
done
