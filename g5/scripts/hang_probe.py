#!/usr/bin/env python3
"""hang_probe.py <monitor.sock> <serial.log> <System.map> [quick]
Runs beside QEMU. Does nothing until the guest reports a soft lockup. Then, through the QEMU monitor:
 - samples the vCPU: PC, LR and the kernel text addresses on the whole stack;
 - reads counters from guest memory twice (jiffies, interrupts, softirqs, and the module counters the guest
   printed as "hangaddr <addr> <name>"), so the rates show what the hang is busy with.
quick: ends QEMU right after that. Otherwise it ends QEMU when the guest printed nothing but stall lines for
10 more minutes. The job fails either way (no G5 END)."""
import bisect, re, socket, subprocess, sys, time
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
s = socket.socket(socket.AF_UNIX)
s.settimeout(5)
while True:
    try:
        s.connect(sock)
        break
    except OSError:
        time.sleep(1)
time.sleep(1)
s.recv(65536)
def cmd(c):
    s.sendall((c + '\n').encode())
    b = b''
    end = time.time() + 5
    while time.time() < end and b.count(b'(qemu) ') < 1:
        b += s.recv(65536)
    return b.decode(errors='replace')
def jit():
    r = cmd('info jit')
    v = [re.search(k + r'\s+(\d+)', r) for k in ('gen code size', 'TB flush count', 'TB invalidate count')]
    return [int(x.group(1)) if x else -1 for x in v]
t0 = time.time()
last, step = 0, 0
while not any('soft lockup' in l for l in lines()):
    time.sleep(2)
    step += 1
    if quick and step % 5 == 0:         # hang hunt: how full QEMU's translation buffer is, and when it is flushed
        try:
            g, fl, inv = jit()
        except OSError:
            continue
        if fl != last or step % 30 == 0:
            print('TBLOG host_s=%.0f gen_code_MB=%.0f flushes=%d invalidated=%d rounds=%d' % (time.time() - t0, g / 1048576, fl, inv, sum(l.startswith('HROUND') for l in lines())), flush=True)
            last = fl
for l in lines():
    m = re.match(r'modules: (.*)', l)
    if m:
        mods = sorted((int(x.split()[2], 16), x.split()[0]) for x in m.group(1).split(';') if len(x.split()) == 3)
extra = sorted(set((int(a, 16), n) for a, n in re.findall(r'hangaddr ([0-9a-f]{8}) (\w+)', '\n'.join(lines()))))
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
def host():
    """what QEMU itself does: its translator counters, CPU time per thread, and the runner's idle/steal time"""
    h = {'t': time.time()}
    for l in cmd('info jit').splitlines():
        m = re.match(r'\s*(TB count|TB flush count|TB invalidate count|TLB full flushes|TLB partial flushes|TLB elided flushes|gen code size)\s+(\d+)', l)
        if m:
            h[m.group(1).replace(' ', '_')] = int(m.group(2))
    try:
        pid = open(log + '.pid').read().strip()
        import os
        for th in os.listdir('/proc/%s/task' % pid):
            f = open('/proc/%s/task/%s/stat' % (pid, th)).read().rsplit(')', 1)
            v = f[1].split()
            h['cpu%%_%s_%s' % (f[0].split('(', 1)[1].replace(' ', '_'), th)] = int(v[11]) + int(v[12])
        v = [int(x) for x in open('/proc/stat').readline().split()[1:]]
        h['host_idle%'], h['host_steal%'] = v[3], v[7]
    except OSError as e:
        print('HANGHOST error', e, flush=True)
    return h
def profile():
    """where the vCPU thread of QEMU spends its time: file offsets in the binary (perf) and call stacks (gdb)"""
    import collections, os
    pid = open(log + '.pid').read().strip()
    tid = max(os.listdir('/proc/%s/task' % pid), key=lambda x: int(open('/proc/%s/task/%s/stat' % (pid, x)).read().rsplit(')', 1)[1].split()[11]))
    maps = []
    for l in open('/proc/%s/maps' % pid):
        f = l.split()
        a, b = (int(x, 16) for x in f[0].split('-'))
        maps.append((a, b, int(f[2], 16), os.path.basename(f[5]) if len(f) > 5 else 'anon'))
    def where(ip):
        for a, b, o, n in maps:
            if a <= ip < b:
                return 'jit' if n == 'anon' else '%s:%x' % (n, ip - a + o)
        return 'kernel'
    run = lambda c: subprocess.run(c, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60).stdout.decode(errors='replace')
    run(['sudo', 'perf', 'record', '-q', '-F', '999', '-t', tid, '-o', '/tmp/hang.perf', '--', 'sleep', '3'])
    ips = [int(x, 16) for x in run(['sudo', 'perf', 'script', '-F', 'ip', '-i', '/tmp/hang.perf']).split() if re.fullmatch(r'[0-9a-f]{6,16}', x)]
    c = collections.Counter(where(x) for x in ips)
    print('HANGPERF samples=%d %s' % (len(ips), ' '.join('%s=%d' % x for x in c.most_common(150))), flush=True)
    for _ in range(6):
        o = run(['sudo', 'gdb', '-p', tid, '-batch', '-nx', '-ex', 'bt 14'])
        print('HANGBT ' + ' '.join(where(int(x, 16)) for x in re.findall(r'^#\d+\s+0x([0-9a-f]+) in', o, re.M)), flush=True)
def guard(f, *a):
    try:
        return f(*a)
    except (OSError, IndexError, subprocess.SubprocessError) as e:
        print('HANGPROBE error', repr(e), flush=True)
k = 0
for wait in (0, 15 if quick else 60):
    time.sleep(wait)
    if quick and k:
        guard(profile)
    c0, h0 = guard(counters), guard(host)
    for _ in range(15):
        guard(sample, k)
        k += 1
        time.sleep(0.3)
    c1, h1 = guard(counters), guard(host)
    if c0 and c1:
        dt = c1['t'] - c0['t']
        print('HANGRATE over %.1fs, per second: %s' % (dt, ' '.join('%s=%.0f' % (n, ((c1[n] - c0[n]) & 0xffffffff) / dt) for n in c1 if n != 't')), flush=True)
    if h0 and h1:
        dt = h1['t'] - h0['t']
        print('HANGHOST over %.1fs, per second (cpu%%: 100 = one host CPU): %s' % (dt, ' '.join('%s=%.0f' % (n, (h1[n] - h0.get(n, 0)) / dt) for n in h1 if n != 't')), flush=True)
        print('HANGHOST totals: %s' % ' '.join('%s=%d' % (n, v) for n, v in h1.items() if n[0] in 'Tg'), flush=True)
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
