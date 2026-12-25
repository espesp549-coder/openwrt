# ping.py <port> <downloads> <uploads> <seconds>: ping (one open connection, 20/s), first byte of new connections, Mbit/s
import os,socket,threading,time,sys
port,nd,nu,T=int(sys.argv[1]),int(sys.argv[2]),int(sys.argv[3]),float(sys.argv[4])
stop=False;dn=[0]*16;up=[0]*16
def con(k):
    s=socket.create_connection((os.environ.get('HOST','127.0.0.1'),port));s.setsockopt(6,1,1);s.settimeout(15);s.sendall(k);return s
def D(i):
    s=con(b'D');b=bytearray(1<<18)
    while not stop:dn[i]+=s.recv_into(b)
    s.close()
def U(i):
    s=con(b'U');s.setsockopt(1,7,65536)
    while not stop:up[i]+=s.send(b'x'*65536)
    s.close()
lat=[];new=[]
def C():
    if not nu:return 0,time.time()
    s=con(b'C');b=b''
    while len(b)<20:b+=s.recv(20)
    s.close();return int(b),time.time()
def P():
    s=con(b'P')
    while not stop:
        t=time.time();s.sendall(b'p'*64);n=0
        while n<64:n+=len(s.recv(64))
        lat.append((time.time()-t)*1000);time.sleep(max(0,.05-(time.time()-t)))
def N():
    while not stop:
        t=time.time();s=con(b'P'+b'p'*64);s.recv(64);new.append((time.time()-t)*1000);s.close();time.sleep(.4)
ts=[threading.Thread(target=f,args=(i,),daemon=True) for f,k in((D,nd),(U,nu)) for i in range(k)]
[t.start() for t in ts];time.sleep(3 if ts else 0)
c0,tc=C();a,t0=sum(dn),time.time();ps=[threading.Thread(target=f,daemon=True) for f in(P,N)];[t.start() for t in ps];time.sleep(T);T=time.time()-t0;d=sum(dn)-a;c1,te=C()
d,u=d*8e-6/T,(c1-c0)*8e-6/(te-tc);stop=True;time.sleep(.1)
q=lambda l,p:sorted(l)[int((len(l)-1)*p)] if l else -1
print(f"ping p50 {q(lat,.5):4.0f} p95 {q(lat,.95):4.0f} | new conn p50 {q(new,.5):4.0f} p95 {q(new,.95):4.0f} | down {d:5.1f} up {u:5.1f} Mbit/s")
import os;os._exit(0)
