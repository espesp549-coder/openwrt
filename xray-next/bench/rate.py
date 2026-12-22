# rate.py <port> <seconds>: one download, Mbit/s of every 2 s
import os,socket,time,sys
s=socket.create_connection((os.environ.get('HOST','127.0.0.1'),int(sys.argv[1])));s.settimeout(20);s.sendall(b'D');b=bytearray(1<<18)
t0=t=time.time();n=0;o=[]
while t-t0<float(sys.argv[2]):
    n+=s.recv_into(b);t=time.time()
    if t-t0>=2*len(o)+2:o.append(round(n*4e-6));n=0
print(*o)
