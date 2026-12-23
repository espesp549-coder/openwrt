# reels.py <port> <seconds> <kbit/s of the video>: swiping through short videos
# Two kept connections. A reel: 1 s pieces of video on one, some images/JSON on the other, a prefetch of the start of the next.
import socket,threading,time,sys,random,os
port,T,br=int(sys.argv[1]),float(sys.argv[2]),float(sys.argv[3])*125
rnd=random.Random(int(os.environ.get("SEED","5")));H=os.environ.get('HOST','127.0.0.1')
class C:
    def __init__(s):s.s=None
    def get(s,n):
        t=time.time()
        if s.s is None:s.s=socket.create_connection((H,port));s.s.setsockopt(6,1,1);s.s.settimeout(30)
        s.s.sendall(b'%-400d\n'%n);b=bytearray(1<<16)
        while n:
            k=s.s.recv_into(b,min(n,65536))
            if not k:raise OSError('closed')
            n-=k
        return time.time()-t
v,a=C(),C();t0=time.time();start=[];stalls=[];piece=[];reels=0;stop=False
def bg():
    r=random.Random(3)
    while not stop:
        try:a.get(r.choice([3000,8000,40000,120000]))
        except OSError:return
        time.sleep(r.uniform(.1,.9))
threading.Thread(target=bg,daemon=True).start()
def bulk():
    s=socket.create_connection((H,port));s.sendall(b'99999999999\n');s.settimeout(30);b=bytearray(1<<18)
    while not stop:down[0]+=s.recv_into(b)
down=[0]
if os.environ.get('BG'):threading.Thread(target=bulk,daemon=True).start();time.sleep(2)
P=int(os.environ.get('PIECE','2'))
have=0                                   # seconds of the next reel fetched ahead
while time.time()-t0<T:
    reels+=1;watch=rnd.choice([1.5,3,5,8,12]);length=15
    s=time.time();got=have
    if got==0:v.get(int(2*br));got=2     # nothing ahead: wait for the first 2 s
    start.append(time.time()-s);play=time.time();end=play+watch;stalled=0;have=0
    while time.time()<end:
        pos=time.time()-play-stalled
        if got-pos<5 and got<length:     # 5 s ahead at most
            d=v.get(int(P*br));piece.append(d);got+=P
            if d>3.2:print("SLOW ends",int(time.time()*1000)%100000,round(d,2),file=sys.stderr)
            pos2=time.time()-play-stalled
            if pos2>got-P:stalled+=pos2-(got-P);stalls.append(pos2-(got-P))
        elif have==0:
            v.get(int(2*br));have=2      # the start of the next one
        else:time.sleep(.1)
stop=True
q=lambda x,p:sorted(x)[min(len(x)-1,int(len(x)*p))] if x else 0
print(f"RAW {sum(stalls):.2f} {len(stalls)} {max(piece or [0]):.2f} {q(piece,.9):.2f} {q(piece,.5):.2f} {sum(start)/len(start):.2f} {down[0]*8e-6/(time.time()-t0):.2f}");print(f"reels {reels} start p50 {q(start,.5):.2f} max {max(start):.2f} s | 2 s piece p50 {q(piece,.5):.2f} p90 {q(piece,.9):.2f} max {max(piece or [0]):.2f} s | stalls {len(stalls)} = {sum(stalls):.1f} s | other {down[0]*8e-6/(time.time()-t0):.1f} Mbit/s")
