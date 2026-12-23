#!/usr/bin/env python3
"""ksyms.py IMAGE[.gz] OUT.bin OUT.syms: the kernel's own symbol table in its own order (the order decides between two
names of one address), and its configuration on stdout. The table reader is the one of the owner's kscan.py."""
import sys, re, struct, gzip, zlib
def main():
    b = open(sys.argv[1], 'rb').read()
    if b[:2] == b'\x1f\x8b': b = gzip.decompress(b)
    w = lambda o: struct.unpack_from('<I', b, o)[0]
    best = None
    for m in re.finditer(rb'\0\0[\x02-\x3c]\0', b):
        o = m.start()
        if o & 3 or o + 512 > len(b): continue
        t = struct.unpack_from('<256H', b, o)
        if not all(0 < y - x < 64 for x, y in zip(t, t[1:])): continue
        for back in range(t[255] + 2, t[255] + 80):
            q = o - back
            if q < 0 or q & 3: continue
            toks = []; p = q
            for i in range(256):
                if p - q != t[i]: break
                e = b.find(b'\0', p, p + 64)
                if e < 0: break
                toks.append(b[p:e]); p = e + 1
            if len(toks) == 256: best = (q, toks); break
        if best: break
    tt, toks = best
    lo = max(0, tt - (6 << 20)) & ~3; run = prev = 0; runs = []
    for o in range(lo, tt, 4):
        v = w(o)
        if 0xc0000000 <= v < 0xffffffff and v >= prev: run += 1
        else:
            if run > 5000: runs.append((o - 4 * run, run))
            run = 1 if v >= 0xc0000000 else 0
        prev = v if v >= 0xc0000000 else 0
    ad, cnt, p = next((s + 4 * (k - c), c, s + 4 * k + pad + 4) for s, k in runs for pad in range(0, 64, 4) for c in [w(s + 4 * k + pad)] if 5000 < c <= k and k - c < 64)
    while b[p] == 0: p += 1
    out = []
    for i in range(cnt):
        l = b[p]; n = b''.join(toks[x] for x in b[p + 1:p + 1 + l]).decode('latin1'); p += 1 + l
        out.append((w(ad + 4 * i), n[0], n[1:]))
    base = next(a for a, t, n in out if n == 'linux_banner') - re.search(rb'Linux version \d+\.\d+\.\d+', b).start()
    open(sys.argv[2], 'wb').write(struct.pack('<I', base) + b)
    open(sys.argv[3], 'w').write(''.join('%08x %s %s\n' % x for x in out))
    i = b.find(b'IKCFG_ST'); sys.stdout.write(zlib.decompressobj(31).decompress(b[i + 8:]).decode() if i >= 0 else '')
main()
