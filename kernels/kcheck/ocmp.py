#!/usr/bin/env python3
"""ocmp.py: compares functions of two sets of .o files without what the linker decides (used as a module).
Branch targets and address words by the symbol they refer to, strings by their text."""
import re, subprocess, os
def funcs(objdump, path):
    d = subprocess.run([objdump, '-drz', path], stdout=subprocess.PIPE, universal_newlines=True).stdout
    secs = {}
    def rodata(sec, off):
        if sec not in secs:
            o = subprocess.run([objdump, '-s', '-z', '-j', sec, path], stdout=subprocess.PIPE, universal_newlines=True).stdout; b = bytearray()
            for l in o.splitlines():
                m = re.match(r'^ ([0-9a-f]+) ((?:[0-9a-f]{2,8} ){1,4})', l)
                if m: b += bytes.fromhex(m.group(2).replace(' ', ''))
            secs[sec] = bytes(b)
        s = secs[sec][off:].split(b'\0')[0]; return repr(s.split(b'/')[-1] if s[:1] == b'/' else s)
    syms = {}
    for l in subprocess.run([objdump, '-t', path], stdout=subprocess.PIPE, universal_newlines=True).stdout.splitlines():
        m = re.match(r'^([0-9a-f]{8}) .{7} (\S+)\s+([0-9a-f]{8}) (?:\.hidden )?(\S+)$', l)
        if m and not m.group(4).startswith(('$', '.L')) and m.group(4) != m.group(2): syms.setdefault(m.group(2), []).append((int(m.group(1), 16), int(m.group(3), 16), m.group(4)))
    clean = lambda n: re.sub(r'\.\d+$', '', n)
    def ref(sec, off):
        if sec.startswith('.rodata.str'): return rodata(sec, off)
        for a, z, n in syms.get(sec, []):
            if a <= off < a + max(z, 1): return '%s+%x' % (clean(n), off - a)
        return '%s+%x' % (sec, off) if not sec.startswith(('.rodata', '.data', '.bss')) else sec
    F = {}; cur = None
    for l in d.splitlines():
        m = re.match(r'^([0-9a-f]{8}) <(\S+)>:$', l)
        if m: cur = F[m.group(2)] = []; continue
        m = re.match(r'^\s+[0-9a-f]+:\t([0-9a-f]{8}) \t(.*)$', l)
        if m and cur is not None:
            t = m.group(2).split('\t;')[0]; w = int(m.group(1), 16)
            b = re.match(r'^(bl?[a-z]*)\t[0-9a-f]+ <(.*)>$', t)
            cur.append(b.group(1) + ' ' + b.group(2) if b else '%08x' % w); continue
        m = re.match(r'^\s+[0-9a-f]+: (R_ARM_\S+)\t(\S+)$', l)
        if m and cur:
            k, s = m.groups()
            if k in ('R_ARM_CALL', 'R_ARM_JUMP24', 'R_ARM_PC24', 'R_ARM_PLT32'): cur[-1] = cur[-1].split()[0] + ' ' + clean(s)
            elif s.startswith('.'): cur[-1] = 'addr ' + ref(s, int(cur[-1], 16))
            elif k != 'R_ARM_V4BX': cur[-1] = 'addr %s+%s' % (clean(s), cur[-1])
    return F
def table(objdump, paths):
    T = {}
    for p in paths:
        if os.path.exists(p):
            for n, c in funcs(objdump, p).items(): T.setdefault(n, []).append(tuple(c))
    return T
