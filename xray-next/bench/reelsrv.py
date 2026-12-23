# 9000: every line is a number of bytes; that many come back on the same connection (keep-alive, like HTTP)
import socket,threading,os
B=os.urandom(1<<20)
def h(c):
    try:
        c.setsockopt(6,1,1);f=c.makefile('rb')
        for l in f:
            n=int(l)
            while n>0:k=min(n,1<<20);c.sendall(B[:k]);n-=k
    except (OSError,ValueError):pass
    c.close()
s=socket.create_server(('127.0.0.1',9000),backlog=200)
while 1:threading.Thread(target=h,args=(s.accept()[0],),daemon=True).start()
