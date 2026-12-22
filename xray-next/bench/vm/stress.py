import socket,threading,time,hashlib,os,random,subprocess,sys
H='172.31.0.2';D='../bench/';md=lambda:open(D+'lifesrv.md5').read()
def st(l):
    time.sleep(1.5);x=[a for a in open('console.log','rb').read().decode('latin1').splitlines() if a.startswith('(old)')];print(l,'|',x[-1].strip(),flush=True)
def con(p,c):
    s=socket.create_connection((H,p),timeout=30);s.sendall(c);return s
bad=[];ok=[0]
def get(p,mb,slow=0,rcv=0):
    try:
        s=con(p,b'send %d\n'%mb);n=0;h=hashlib.md5();left=1<<20;m=md();s.settimeout(40)
        if rcv:s.setsockopt(1,8,rcv)
        while n<mb<<20:
            d=s.recv(min(left,1<<16))
            if not d:raise OSError('short %d'%n)
            h.update(d);n+=len(d);left-=len(d)
            if left==0:
                if h.hexdigest()!=m:raise OSError('CORRUPT')
                h=hashlib.md5();left=1<<20
            if slow:time.sleep(slow)
        ok[0]+=1;s.close()
    except OSError as e:bad.append((p,mb,slow,repr(e)))
def abort(p,k):
    for _ in range(k):
        try:
            s=con(p,b'send 4\n');t=time.time()+random.random()*.25;s.settimeout(1)
            while time.time()<t:s.recv(65536)
            if random.random()<.5:s.setsockopt(1,13,b'\1\0\0\0\0\0\0\0')
            s.close()
        except OSError:pass
def par(*a):
    ts=[threading.Thread(target=f,args=x) for f,x in a];[t.start() for t in ts];[t.join() for t in ts]
st('start')
P=[(21000,),(21001,)]
par(*[(get,(p,6)) for p in(21000,21001) for _ in range(2)],(get,(21000,3,.02)),(get,(21001,3,.02,20000)));st('download + slow device');print(' ok',ok,'bad',bad,flush=True)
par(*[(abort,(p,12)) for p in(21000,21001) for _ in range(8)],(get,(21001,8)));st('192 aborts in mid-download');print(' ok',ok,'bad',bad,flush=True)
link=int(open('pids').read().split()[0])
def cut():
    time.sleep(1.5);os.kill(link,19);time.sleep(7);os.kill(link,18)
par((cut,()),(get,(21000,10)),(get,(21001,10)));st('link dead for 7 s');print(' ok',ok,'bad',bad,flush=True)
time.sleep(9);st('9 s quiet');time.sleep(5);st('5 s more')
