#!/usr/bin/env python3
# par.py N URL_PORT WANT_SHA SIZE [bytes_per_s]: N parallel downloads of f20m.bin from 10.0.0.1 in ONE process.
# (50 curl + 50 sha256sum processes starved the single vCPU for >15 s at the start, so the lease ran out before any traffic.)
# Prints one line per flow that is not right, then "<matched>".
import selectors, socket, hashlib, sys, time
n, port, want, size = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], int(sys.argv[4])
rate = int(sys.argv[5]) if len(sys.argv) > 5 else 0
class F: pass
sel = selectors.DefaultSelector(); fl = []; wait = []
for i in range(n):
    f = F(); f.i = i + 1; f.h = hashlib.sha256(); f.n = 0; f.hdr = b''; f.body = False; f.err = 'open'; f.t0 = time.monotonic(); f.last = f.t0
    f.s = socket.create_connection(('10.0.0.1', port), 300)
    f.s.sendall(b'GET /f20m.bin HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n'); f.s.setblocking(False)
    sel.register(f.s, selectors.EVENT_READ, f); fl.append(f)
live = n; cap = 16384 if rate else 262144
def end(f, why):
    global live
    f.err = why; live -= 1; f.s.close()
while live:
    now = time.monotonic()
    for f in [w for w in wait if w.at <= now]:
        wait.remove(f); sel.register(f.s, selectors.EVENT_READ, f)
    if not sel.get_map(): time.sleep(0.01); continue
    for k, _ in sel.select(0.02 if wait else 5):
        f = k.data
        try: b = f.s.recv(cap)
        except BlockingIOError: continue
        except OSError as e: sel.unregister(f.s); end(f, repr(e)); continue
        if not b: sel.unregister(f.s); end(f, 'eof'); continue
        f.last = time.monotonic()
        if not f.body:
            f.hdr += b; p = f.hdr.find(b'\r\n\r\n')
            if p < 0: continue
            b = f.hdr[p + 4:]; f.body = True
        f.h.update(b); f.n += len(b)
        if rate:
            f.at = f.t0 + f.n / rate
            if f.at > f.last: sel.unregister(f.s); wait.append(f)
    now = time.monotonic()
    for f in fl:
        if f.err == 'open' and f not in wait and now - f.last > 300: sel.unregister(f.s); end(f, 'no data for 300 s')
ok = 0
for f in fl:
    if f.n == size and f.h.hexdigest() == want: ok += 1
    else: print('   parallel #%d: bytes=%d/%d end=%s sha=%s' % (f.i, f.n, size, f.err, f.h.hexdigest()[:16]), file=sys.stderr)
print(ok)
