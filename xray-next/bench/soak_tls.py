import socket,os,time,threading,subprocess,random,signal
NS=['ip','netns','exec','xsrv']
pid={n:int(open(n+'.pid').read()) for n in('old','new')}
def st(n):
    p=pid[n];f=open(f'/proc/{p}/stat').read().rsplit(')',1)[1].split()
    r=[l for l in open(f'/proc/{p}/status') if l.startswith('RssAnon')][0].split()[1]
    return dict(cpu=(int(f[11])+int(f[12]))*10,rss=int(r),fd=len(os.listdir(f'/proc/{p}/fd')),thr=int(f[17]))
def abort(port,k):
    for _ in range(k):
        s=socket.socket();s.settimeout(3)
        try:
            s.connect(('127.0.0.1',port));s.send(os.urandom(random.choice([1,300])))
            m=random.random()
            if m<.5: s.setsockopt(socket.SOL_SOCKET,socket.SO_LINGER,b'\1\0\0\0\0\0\0\0')
            time.sleep(random.random()*.06)
        except OSError: pass
        s.close()
def both(label,f):
    a={n:st(n) for n in pid};ts=[threading.Thread(target=f,args=(b,)) for b in(20000,21000) for _ in range(1)]
    [t.start() for t in ts];[t.join() for t in ts];b={n:st(n) for n in pid}
    for n in pid: print(f"{label:22s} {n} cpu+{b[n]['cpu']-a[n]['cpu']:5d}ms rss {b[n]['rss']}K fd {b[n]['fd']} threads {b[n]['thr']}",flush=True)
def storm(base,k=60):
    ts=[threading.Thread(target=abort,args=(base+o,k)) for o in(1,2,11,12) for _ in range(6)]
    [t.start() for t in ts];[t.join() for t in ts]
both('start',lambda b:None)
for i in range(3): both(f'aborts {i+1} (1440)',storm)
subprocess.run(NS+['ip','link','set','ts0','down']);both('outage, 240 tries',lambda b:storm(b,10))
subprocess.run(NS+['ip','link','set','ts0','up']);
both('settle 12s',lambda b:time.sleep(12))
both('idle 10s',lambda b:time.sleep(10))
