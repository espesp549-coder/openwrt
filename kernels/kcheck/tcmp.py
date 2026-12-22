#!/usr/bin/env python3
"""tcmp.py OBJDUMP FUNCS REFDIR DIR: which checked functions differ between two sets of objects"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import ocmp
objdump, funcs, a, b = sys.argv[1:5]; W = open(funcs).read().split()
def load(d): return ocmp.table(objdump, sorted(os.path.join(r, f) for r, _, fs in os.walk(d) for f in fs if f.endswith('.o')))
A, B = load(a), load(b); nf = [n for n in W if n not in A]; df = [n for n in W if n in A and sorted(A[n]) != sorted(B.get(n, []))]
print('checked functions compared: %d, different: %d%s' % (len(W) - len(nf), len(df), ': ' + ' '.join(df) if df else ''))
print('not among these objects: %s' % (' '.join(nf) or 'none'))
