#!/usr/bin/env python3
"""hang_probe.py <monitor.sock> <serial.log> <System.map>
Runs beside QEMU. Does nothing until the guest reports a soft lockup. Then it samples the vCPU (PC, LR and
the kernel text addresses on the stack) through the QEMU monitor, so a hang shows where it loops. If the guest
prints nothing but stall lines for 10 more minutes, it ends QEMU: the job fails either way (no G5 END)."""
import bisect, re, socket, sys, time
sock, log, smap = sys.argv[1:4]
syms = []
try:
    for l in open(smap):
        a, t, n = l.split()[:3]
        if t in 'tTwW' and int(a, 16) >= 0xc0000000 and not n.startswith('$'):
            syms.append((int(a, 16), n))
except OSError:
    pass
syms.sort()
addrs = [s[0] for s in syms]
def name(a):
    if 0xbf000000 <= a < 0xc0000000:
        return 'MODULE:%08x' % a
    i = bisect.bisect_right(addrs, a) - 1
    if i < 0 or i + 1 >= len(addrs) or a >= addrs[-1]:
        return None
    return '%s+0x%x' % (syms[i][1], a - syms[i][0])
def lines():
    try:
        return open(log, errors='replace').read().splitlines()
    except OSError:
        return []
def real(ls):
    return sum(1 for l in ls if not re.search(r'detected stalls|Stall ended|soft lockup|lease expired', l))
def cmd(s, c):
    s.sendall((c + '\n').encode())
    b = b''
    end = time.time() + 5
    while time.time() < end and b.count(b'(qemu) ') < 1:
        b += s.recv(65536)
    return b.decode(errors='replace')
while not any('soft lockup' in l for l in lines()):
    time.sleep(5)
s = socket.socket(socket.AF_UNIX)
s.settimeout(5)
s.connect(sock)
time.sleep(1)
s.recv(65536)
def sample(k):
    r = cmd(s, 'info registers')
    v = {int(n): int(x, 16) for n, x in re.findall(r'R(\d\d)=([0-9a-f]{8})', r)}
    if 15 not in v:
        return
    st = cmd(s, 'x /160wx 0x%08x' % v[13])
    fr = [name(int(x, 16)) for x in re.findall(r'0x([0-9a-f]{8})', st)]
    fr = [f for f in fr if f]
    print('HANGPROBE %d pc=%s lr=%s stack=%s' % (k, name(v[15]) or hex(v[15]), name(v[14]) or hex(v[14]), ' '.join(fr[:22])), flush=True)
k = 0
for wait in (0, 60):
    time.sleep(wait)
    for _ in range(15):
        try:
            sample(k)
        except (OSError, socket.timeout) as e:
            print('HANGPROBE error', e, flush=True)
        k += 1
        time.sleep(0.3)
n = real(lines())
t = time.time()
while time.time() - t < 600:
    time.sleep(10)
    m = real(lines())
    if m != n:
        n, t = m, time.time()
print('HANGPROBE guest printed nothing for 10 min after a soft lockup: ending QEMU', flush=True)
s.sendall(b'quit\n')
