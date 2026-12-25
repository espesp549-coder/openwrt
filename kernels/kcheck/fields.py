#!/usr/bin/env python3
"""fields.py TREE OBJDIR FUNCS OUT.md [PART/PARTS] -- make command...: which checked function shows the place of which struct field.
For every field in fields.txt: the field alone is moved to the end of its struct in the header (all others stay where they
are), the kernel's objects are compiled again, and the checked functions whose code changes are listed. A dummy member of
the same type at the end is the base of the comparison, so a change of sizeof does not count."""
import sys, re, os, subprocess
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here); import ocmp
i = sys.argv.index('--'); tree, od, fl, out = sys.argv[1:5]; part = sys.argv[5] if i > 5 else '0/1'; mk = sys.argv[i + 1:]
OBJ = os.environ['OBJS'].split(); objdump = os.environ['OBJDUMP']; want = set(open(fl).read().split())
def build():
    r = subprocess.run(mk + ['-k'] + OBJ, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
    bad = [l for l in r.stdout.splitlines() if re.search(r' error: ', l)]
    for f in set(re.findall(r'\*\*\* \[(?:\S+: )?(\S+?\.o)\]', r.stdout)):
        if os.path.exists(od + '/' + f): os.remove(od + '/' + f)
    T = ocmp.table(objdump, [od + '/' + o for o in OBJ])
    if len(want & set(T)) < 20: print(r.stdout[-3000:]); sys.exit('only %d checked functions compiled' % len(want & set(T)))
    return T, bad
def edit(t, st, f, decl, move):
    m = re.search(r'^struct %s \{.*?^\}' % st, t, re.S | re.M); b = m.group(0)
    if move:
        body = re.sub(r'/\*.*?\*/', lambda c: re.sub(r'[^\n]', ' ', c.group(0)), b, flags=re.S)       # same length, no comments
        k = [x for x in re.finditer(r'(?<![\w>.])%s(?=\s*[;,:\[)])' % re.escape(f), body)]
        assert k, (st, f); x = k[0]; b = b[:x.start()] + 'xg_was_' + f + b[x.end():]; add = decl
    else: add = re.sub(r'(?<![\w>.])%s(?=\s*[;,:\[)])' % re.escape(f), 'xg_dummy', decl, 1)
    return t[:m.start()] + b[:-1] + add + ' }' + t[m.end():]     # on the line of the brace: no line number changes
F = [[x.strip() for x in l.split('|')] for l in open(here + '/fields.txt') if l.strip() and l[0] != '#']
p, n = map(int, part.split('/')); F = F[p::n]; R = []; bases = {}
for st, h, f, decl, rev in F:
    path = tree + '/' + h; orig = open(path).read()
    try:
        key = (st, re.sub(r'\b%s\b' % f, '_', decl))
        if key not in bases: open(path, 'w').write(edit(orig, st, f, decl, False)); bases[key] = build()
        open(path, 'w').write(edit(orig, st, f, decl, True)); now, bad = build()
    finally: open(path, 'w').write(orig)
    base = bases[key][0]; ch = sorted(x for x in want & set(base) if x in now and now[x] != base[x]); lost = sorted(x for x in want & set(base) if x not in now)
    R.append('| %s.%s | %s | %s | %s |' % (st, f, rev, 'PROVEN' if ch else 'NOT PROVEN', ' '.join(ch[:6]) + (' and %d more' % (len(ch) - 6) if len(ch) > 6 else '') + (' (not compiled: %d functions, %s)' % (len(lost), bad[0][:90] if bad else '') if lost else '')))
    print(R[-1], flush=True)
open(out, 'w').write('\n'.join(R) + '\n')
build()
