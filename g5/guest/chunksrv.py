#!/usr/bin/env python3
# Test server for r10 (ns srv, port 8090). GET /<file>: sends /srv/g5/<file> in writes of 3 to 12 KB with
# TCP_NODELAY, so short segments appear in the middle of a download. PUT /up: reads the body, answers its sha256.
import socket, threading, random, hashlib, os, sys
ROOT = '/srv/g5'
def handle(c):
    try:
        c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        f = c.makefile('rb')
        line = f.readline().decode('latin1').split()
        hdr = {}
        while True:
            h = f.readline()
            if h in (b'\r\n', b'\n', b''): break
            k, _, v = h.decode('latin1').partition(':'); hdr[k.strip().lower()] = v.strip()
        if len(line) < 2: return
        if line[0] == 'PUT' or line[0] == 'POST':
            n = int(hdr.get('content-length', '0')); s = hashlib.sha256(); left = n
            if hdr.get('expect', '').lower() == '100-continue': c.sendall(b'HTTP/1.1 100 Continue\r\n\r\n')
            while left:
                b = f.read(min(65536, left))
                if not b: break
                s.update(b); left -= len(b)
            body = (s.hexdigest() + '\n').encode()
            c.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n' % len(body) + body)
            return
        p = os.path.join(ROOT, os.path.basename(line[1].split('?')[0]))
        size = os.path.getsize(p)
        c.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n' % size)
        rnd = random.Random()
        with open(p, 'rb') as fh:
            while True:
                b = fh.read(rnd.randint(3072, 12288))
                if not b: break
                c.sendall(b)
    except Exception as e:
        sys.stderr.write('chunksrv: %r\n' % (e,))
    finally:
        try: c.close()
        except Exception: pass
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind((sys.argv[1] if len(sys.argv) > 1 else '10.0.0.1', 8090)); s.listen(128)
while True:
    c, _ = s.accept(); threading.Thread(target=handle, args=(c,), daemon=True).start()
