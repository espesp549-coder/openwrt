import socket,time,threading,subprocess,sys
X=['ip','netns','exec','xsrv','iptables']
def q(port,to=6):
    s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);s.settimeout(to);t=time.time();s.sendto(b'x'*40,('127.0.0.1',port))
    try:s.recv(100);return round((time.time()-t)*1000)
    except OSError:return 'LOST'
def many(port,k):
    r=[None]*k
    def f(i):r[i]=q(port)
    ts=[threading.Thread(target=f,args=(i,)) for i in range(k)];[t.start() for t in ts];[t.join() for t in ts]
    return sorted(r,key=lambda x:99999 if x=='LOST' else x)
def both(l,f):
    r={};ts=[threading.Thread(target=lambda n=n,p=p:r.__setitem__(n,f(p))) for n,p in(('old',20000),('new',21000))]
    [t.start() for t in ts];[t.join() for t in ts]
    for n in('old','new'):print(f'{l:24s}{n}: {r[n]}',flush=True)
def tcp(p):
    t=time.time();s=socket.create_connection(('127.0.0.1',p+54));s.settimeout(5);return s
both('first query',lambda p:q(p+53))
both('warm query',lambda p:q(p+53))
both('20 names at once',lambda p:many(p+53,20))
time.sleep(38)
both('after 38s quiet',lambda p:q(p+53))
# the live connections die silently: drop their packets both ways, new ones pass
out=subprocess.run(['ip','netns','exec','xsrv','ss','-Htn','state','established'],capture_output=True,text=True).stdout
ports={l.split()[3].rsplit(':',1)[1] for l in out.splitlines() if l.split()[2].endswith(':7001')}
for x in ports:
    subprocess.run(X+['-A','INPUT','-p','tcp','--sport',x,'-j','DROP']);subprocess.run(X+['-A','OUTPUT','-p','tcp','--dport',x,'-j','DROP'])
print('killed',len(ports))
both('silent death, 5 tries',lambda p:[q(p+53,2) for _ in range(5)])
