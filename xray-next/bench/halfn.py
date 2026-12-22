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

import time,os
def many(k,offs):
    c=collections.Counter()
    def f(v,b,o):
        try:r=half(b+o)
        except OSError as e:r=repr(e)
        c[v,'ok' if r=='ok' else r]+=1
    ts=[threading.Thread(target=f,args=(v,b,o)) for v,b in V.items() for o in offs for _ in range(k)]
    [t.start() for t in ts];[t.join() for t in ts];return dict(c)
for k in(2,2,2,2,2,2,2,2):print('light',many(k,(1,11)),flush=True)
print('heavy',many(14,(11,)))
def fds():return {v:len(os.listdir('/proc/'+open(v+'.pid').read().strip()+'/fd')) for v in V}
print(fds());time.sleep(12);print('12 s later',fds())
