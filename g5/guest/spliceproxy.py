#!/usr/bin/env python3
# TCP proxy on the router like Xray: client -> server bytes by recv/send, server -> client by
# splice(socket -> pipe -> socket) through libc (Python 3.9 has no os.splice). usage: spliceproxy.py LISTEN_IP PORT DEST_IP DEST_PORT
import socket, threading, os, sys, ctypes
libc = ctypes.CDLL('libc.so.6', use_errno=True)
libc.splice.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_uint]
libc.splice.restype = ctypes.c_ssize_t
# NONBLOCK on the way in (as Go does): the socket still waits for data, but a full pipe returns instead of
# waiting for a reader, which here is this same thread (that hung the first version of this proxy).
SPLICE_F_MOVE, SPLICE_F_NONBLOCK = 1, 2
stats = {'spliced': 0}
def up(a, b):
    try:
        while True:
            d = a.recv(65536)
            if not d: break
            b.sendall(d)
    except Exception: pass
    try: b.shutdown(socket.SHUT_WR)
    except Exception: pass
def down(src, dst):
    r, w = os.pipe()
    try:
        while True:
            n = libc.splice(src.fileno(), None, w, None, 262144, SPLICE_F_MOVE | SPLICE_F_NONBLOCK)
            if n <= 0: break
            left = n
            while left:
                m = libc.splice(r, None, dst.fileno(), None, left, SPLICE_F_MOVE)
                if m <= 0: raise OSError(ctypes.get_errno(), 'splice out')
                left -= m
            stats['spliced'] += n
    except Exception as e:
        sys.stderr.write('spliceproxy: %r\n' % (e,))
    finally:
        sys.stderr.write('spliceproxy: down done, spliced total %d\n' % stats['spliced']); sys.stderr.flush()
        os.close(r); os.close(w)
        for s in (src, dst):
            try: s.close()
            except Exception: pass
def serve(c):
    sys.stderr.write('spliceproxy: client %r -> %s:%s\n' % (c.getpeername(), sys.argv[3], sys.argv[4])); sys.stderr.flush()
    s = socket.create_connection((sys.argv[3], int(sys.argv[4])))
    sys.stderr.write('spliceproxy: connected\n'); sys.stderr.flush()
    threading.Thread(target=up, args=(c, s), daemon=True).start()
    down(s, c)
L = socket.socket(); L.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
L.bind((sys.argv[1], int(sys.argv[2]))); L.listen(64)
while True:
    c, _ = L.accept(); threading.Thread(target=serve, args=(c,), daemon=True).start()
