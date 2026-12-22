#!/usr/bin/env python3
"""pv.py K.bin K.syms BYTE OUT.bin: does to the image what the kernel does at boot (__fixup_a_pv_table, ARM, no LPAE)."""
import sys, struct
b = bytearray(open(sys.argv[1], 'rb').read()); base = struct.unpack_from('<I', b)[0]; v = int(sys.argv[3], 0)
s = {l.split()[2]: int(l.split()[0], 16) for l in open(sys.argv[2])}; n = 0
for a in range(s['__pv_table_begin'], s['__pv_table_end'], 4):
    o = struct.unpack_from('<I', b, a - base + 4)[0] - base + 4; w = struct.unpack_from('<I', b, o)[0]
    w = (w & ~0xff) | v if w & 0xf00 else w & ~0x400000; struct.pack_into('<I', b, o, w); n += 1
open(sys.argv[4], 'wb').write(b); print('patched', n, 'places as at boot, byte', hex(v))
