import socket,threading,time,hashlib,os,subprocess,collections
R=collections.defaultdict(dict)
V={'old':20000,'new':21000,'race':22000}
def con(p,cmd):
    s=socket.create_connection(('127.0.0.1',p));s.settimeout(30);s.sendall(cmd);return s
def rd(s):
    b=b''
    while 1:
        d=s.recv(65536)
        if not d:return b
        b+=d
def quiet(p):
    s=con(p,b'quiet 15\n')
    for _ in range(2):
        d=b''
        while len(d)<2:
            x=s.recv(2-len(d))
            if not x:return 'closed early'
            d+=x
        s.sendall(b'me')
    return 'ok' if rd(s)==b'' else 'bad'
def half(p):
    b=os.urandom(300000);s=con(p,b'half 500000\n');s.sendall(b);s.shutdown(1);d=rd(s)
    return 'ok' if d[:16]==hashlib.md5(b).digest() and len(d)==500016 else f'bad {len(d)}'
def drip(p):
    d=rd(con(p,b'drip 80\n'));return 'ok' if d==bytes(range(80)) else f'bad {len(d)}'
def stall(p):
    s=con(p,b'send 8\n');time.sleep(12);d=rd(s);m=open('lifesrv.md5').read()
    return 'ok' if len(d)==8<<20 and all(hashlib.md5(d[i<<20:(i+1)<<20]).hexdigest()==m for i in range(8)) else f'bad {len(d)}'
def run(tests,offs):
    ts=[]
    for v,b in V.items():
        for o in offs:
            for t in tests:
                def f(v=v,b=b,o=o,t=t):
                    try:r=t(b+o)
                    except OSError as e:r=repr(e)
                    R[v][t.__name__,o]=r
                ts.append(threading.Thread(target=f))
    [t.start() for t in ts];[t.join() for t in ts]
    for v in V:
        bad={k:r for k,r in R[v].items() if r!='ok'};print(v,len(R[v])-len(bad),'ok',bad or '',flush=True)
    R.clear()
A=(0,1,2,3,10,11,12,13)
print('## half-closed');run([half,drip,stall],A)
pid=open('pids').read().split();NS=['ip','netns','exec','xsrv']
print('## server restart')
bg=[threading.Thread(target=lambda b=b,o=o:_try(b+o)) for b in V.values() for o in A]
def _try(p):
    try:rd(con(p,b'drip 40\n'))
    except OSError:pass
[t.start() for t in bg];time.sleep(1);os.kill(int(pid[2]),9);time.sleep(1)
# meanwhile: a server that answers junk on the same ports
junk=subprocess.Popen(NS+['python3','junk.py']);time.sleep(.5)
def poke(p):
    for _ in range(25):
        try:
            s=con(p,b'send 1\n');s.settimeout(.5);s.recv(100);s.close()
        except OSError:pass
ts=[threading.Thread(target=poke,args=(b+o,)) for b in V.values() for o in A];[t.start() for t in ts];[t.join() for t in ts]
junk.kill();junk.wait();time.sleep(.3)
srv=subprocess.Popen(NS+['../stock.amd','run','-c','srv.json'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL);open('pids','a').write(f'{srv.pid}\n');time.sleep(1.5)
run([half],A)
for v in V:
    p=open(v+'.pid').read().strip();print(v,'alive' if os.path.exists(f'/proc/{p}') else 'DEAD','fds',len(os.listdir(f'/proc/{p}/fd')))
