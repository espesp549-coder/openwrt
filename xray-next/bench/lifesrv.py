import socket,threading,time,hashlib,os
B=os.urandom(1<<20)
def h(c):
    try:
        f=c.makefile('rb');cmd,n=f.readline().split();n=int(n)
        if cmd==b'quiet':
            for _ in range(2):
                time.sleep(n);c.sendall(b'ok');f.read(2)
        elif cmd==b'half':
            d=f.read(300000);time.sleep(.3);c.sendall(hashlib.md5(d).digest()+B[:n])
        elif cmd==b'drip':
            for i in range(n):c.sendall(bytes([i%256]));time.sleep(.3)
        elif cmd==b'send':
            for i in range(n):c.sendall(B)
        c.shutdown(1);f.read()
    except OSError:pass
    c.close()
s=socket.create_server(('127.0.0.1',9000),backlog=500)
open('lifesrv.md5','w').write(hashlib.md5(B).hexdigest())
while 1:threading.Thread(target=h,args=(s.accept()[0],),daemon=True).start()
