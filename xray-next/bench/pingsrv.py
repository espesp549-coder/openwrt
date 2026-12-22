# 9000: 'P' echoes 64-byte messages; 'D' sends for ever; 'U' swallows
import socket,threading
got={}
B=b'x'*65536
def h(c):
    try:
        c.setsockopt(6,1,1);k=c.recv(1)
        if k==b'P':
            while 1:
                d=c.recv(64)
                if not d:break
                c.sendall(d)
        elif k==b'C':c.sendall(b'%020d'%sum(list(got.values())))
        elif k==b'D':
            while 1:c.sendall(B)
        else:
            while 1:
                d=len(c.recv(1<<20))
                if not d:break
                got[threading.get_ident()]=got.get(threading.get_ident(),0)+d
    except OSError:pass
    c.close()
s=socket.create_server(('127.0.0.1',9000),backlog=200)
while 1:threading.Thread(target=h,args=(s.accept()[0],),daemon=True).start()
