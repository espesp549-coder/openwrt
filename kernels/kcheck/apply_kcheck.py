#!/usr/bin/env python3
"""apply_kcheck.py xlite_gro.c: puts xlite_gro_kcheck.h in the place of xg_fingerprint(). Nothing else changes.
Works on every revision that has the function (r9, r10.x). Without XG_KC_FILE defined the old check is compiled as before."""
import sys, re
p = sys.argv[1]; t = open(p).read()
a = re.search(r'^static int xg_fingerprint\(void\)\n\{.*?^\}\n', t, re.S | re.M); assert a and t.count('err = xg_fingerprint();') == 1 and 'XG_KC_FILE' not in t
t = t[:a.start()] + '#ifdef XG_KC_FILE\n#include "xlite_gro_kcheck.h"\n#define xg_fingerprint xg_kernel_check\n#else\n' + a.group(0) + '#endif\n' + t[a.end():]
b = '#ifndef XG_FP_FILE\n'; assert t.count(b) == 1
i = t.index(b); j = t.index('#include XG_FP_FILE\n') + len('#include XG_FP_FILE\n')
t = t[:i] + '#ifndef XG_KC_FILE\n' + t[i:j] + '#endif\n' + t[j:]
open(p, 'w').write(t)
