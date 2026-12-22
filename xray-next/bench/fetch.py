# fetch.py <port>: seconds to get 1, 5 and 20 MB on a new connection, after a pause; median of 3
import os,socket,time,sys
o=[]
for mb in(1,5,20):
    r=[]
    for _ in range(3):
        t=time.time();s=socket.create_connection((os.environ.get('HOST','127.0.0.1'),int(sys.argv[1])));s.sendall(b'D');n=0;b=bytearray(1<<18)
        while n<mb<<20:n+=s.recv_into(b)
        r.append(time.time()-t);s.close();time.sleep(.8)
    o.append(f"{mb}MB {sorted(r)[1]:.2f}s")
print(' '.join(o))
