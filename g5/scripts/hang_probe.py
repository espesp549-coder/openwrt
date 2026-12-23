#!/usr/bin/env python3
"""hang_probe.py <monitor.sock> <serial.log> <System.map> [quick]
Runs beside QEMU. Does nothing until the guest reports a soft lockup. Then, through the QEMU monitor:
 - samples the vCPU: PC, LR and the kernel text addresses on the whole stack;
 - reads counters from guest memory twice (jiffies, interrupts, softirqs, and the module counters the guest
   printed as "hangaddr <addr> <name>"), so the rates show what the hang is busy with.
quick: ends QEMU right after that. Otherwise it ends QEMU when the guest printed nothing but stall lines for
10 more minutes. The job fails either way (no G5 END)."""
import bisect, re, socket, sys, time
sock, log, smap = sys.argv[1:4]
quick = len(sys.argv) > 4 and sys.argv[4] == 'quick'
syms, data = [], {}
try:
    for l in open(smap):
        a, t, n = l.split()[:3]
        a = int(a, 16)
        data[n] = a
        if t in 'tTwW' and a >= 0xc0000000 and not n.startswith('$'):
            syms.append((a, n))
except OSError:
    pass
syms.sort()
addrs = [s[0] for s in syms]
etext = data.get('_etext', 0xffffffff)
SOFT = 'HI TIMER NET_TX NET_RX BLOCK IOPOLL TASKLET SCHED HRTIMER RCU'.split()
def lines():
    try:
        return open(log, errors='replace').read().splitlines()
    except OSError:
        return []
mods = []
def name(a):
    if 0xbf000000 <= a < 0xc0000000:
        m = [n for b, n in mods if a >= b]
        return '[%s]%08x' % (m[-1] if m else 'module', a)
    i = bisect.bisect_right(addrs, a) - 1
    if i < 0 or a >= etext:
        return None
    return '%s+0x%x' % (syms[i][1], a - syms[i][0])
def real(ls):
    return sum(1 for l in ls if not re.search(r'detected stalls|Stall ended|soft lockup|lease expired', l))
while not any('soft lockup' in l for l in lines()):
    time.sleep(2)
for l in lines():
    m = re.match(r'modules: (.*)', l)
    if m:
        mods = sorted((int(x.split()[2], 16), x.split()[0]) for x in m.group(1).split(';') if len(x.split()) == 3)
extra = sorted(set((int(a, 16), n) for a, n in re.findall(r'hangaddr ([0-9a-f]{8}) (\w+)', '\n'.join(lines()))))
s = socket.socket(socket.AF_UNIX)
s.settimeout(5)
s.connect(sock)
time.sleep(1)
s.recv(65536)
def cmd(c):
    s.sendall((c + '\n').encode())
    b = b''
    end = time.time() + 5
    while time.time() < end and b.count(b'(qemu) ') < 1:
        b += s.recv(65536)
    return b.decode(errors='replace')
def words(a, n):
    r = cmd('x /%dwx 0x%08x' % (n, a))
    return [int(x, 16) for l in r.splitlines() if ':' in l for x in re.findall(r'0x([0-9a-f]{8})', l.split(':', 1)[1])]
def counters():
    c = {'t': time.time()}
    if 'jiffies' in data:
        c['jiffies'] = words(data['jiffies'], 1)[0]
    if 'kstat' in data:
        w = words(data['kstat'], 11)
        c['irqs'] = w[0]
        for i, n in enumerate(SOFT):
            c['softirq_' + n] = w[1 + i]
    for a, n in extra:
        c[n] = words(a, 1)[0]
    return c
def sample(k):
    r = cmd('info registers')
    v = {int(n): int(x, 16) for n, x in re.findall(r'R(\d\d)=([0-9a-f]{8})', r)}
    if 15 not in v:
        return
    sp = v[13]
    fr = [name(x) for x in words(sp, min(2048, ((sp | 0x1fff) + 1 - sp) // 4))]
    fr = [f for i, f in enumerate(fr) if f and (i == 0 or f != fr[i - 1])]
    print('HANGPROBE %d pc=%s lr=%s stack=%s' % (k, name(v[15]) or hex(v[15]), name(v[14]) or hex(v[14]), ' '.join(fr)), flush=True)
def guard(f, *a):
    try:
        return f(*a)
    except (OSError, IndexError) as e:
        print('HANGPROBE error', repr(e), flush=True)
k = 0
for wait in (0, 15 if quick else 60):
    time.sleep(wait)
    c0 = guard(counters)
    for _ in range(15):
        guard(sample, k)
        k += 1
        time.sleep(0.3)
    c1 = guard(counters)
    if c0 and c1:
        dt = c1['t'] - c0['t']
        print('HANGRATE over %.1fs, per second: %s' % (dt, ' '.join('%s=%.0f' % (n, ((c1[n] - c0[n]) & 0xffffffff) / dt) for n in c1 if n != 't')), flush=True)
if not quick:
    n = real(lines())
    t = time.time()
    while time.time() - t < 600:
        time.sleep(10)
        m = real(lines())
        if m != n:
            n, t = m, time.time()
print('HANGPROBE ending QEMU', flush=True)
s.sendall(b'quit\n')
time.sleep(1)
