# probe.py FILE...: is a firmware file readable, compressed or encrypted? Looks only, decrypts nothing.
import sys, math, collections, os
for f in sys.argv[1:]:
    b = open(f, 'rb').read(); n = len(b); print('==', os.path.basename(f), n, 'bytes, mod 16 =', n % 16)
    e = []
    for o in range(0, n - (1 << 20), 1 << 20):
        c = collections.Counter(b[o:o + (1 << 20)]); e.append(-sum(v / (1 << 20) * math.log2(v / (1 << 20)) for v in c.values()))
    print('  entropy per MB: min %.5f max %.5f (random data: 7.9998)' % (min(e), max(e)))
    blk = collections.Counter(b[i:i + 16] for i in range(0, min(n, 64 << 20) & ~15, 16)); r = [(k.hex(), v) for k, v in blk.most_common(4) if v > 1]
    print('  repeated 16-byte blocks:', r or 'none')
    for t in (b'ANDROID!', b'UBI#', b'hsqs', b'Linux version', b'SPKG', b'BOOT', b'APPS', b'9X50', b'NTG9X50C', b'\xd0\x0d\xfe\xed', b'-----BEGIN', b'Salted__', b'PK\3\4'): print('  %r: %d' % (t, b.count(t)), end='')
    print('\n  head', b[:64].hex(), '\n  tail', b[-64:].hex())
