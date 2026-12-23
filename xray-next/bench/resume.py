# resume.py <port> <sec>: pauses of a download, and what arrives in the 3 s after each
import socket,time,sys,os
s=socket.create_connection(('127.0.0.1',int(sys.argv[1])));s.sendall(b'99999999999\n');s.settimeout(30)
T=float(sys.argv[2]);t0=l=time.time();b=bytearray(1<<18);ev=[];p=[]
while l-t0<T:
    n=s.recv_into(b);t=time.time();ev.append((t,n))
    if t-l>.6:p.append((l,t))
    l=t
out=[]
for a,e in p:
    out.append(f"{e-a:.2f}s->{sum(n for t,n in ev if e<=t<e+3)*8e-6/3:.0f}")
print("RAW",' '.join(out),"| total %.1f Mbit/s"%(sum(n for _,n in ev)*8e-6/T))
