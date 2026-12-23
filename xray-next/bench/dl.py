# dl.py <port> <sec> x: one long download, Mbit/s and pings are not looked at
import socket,sys,time,os
s=socket.create_connection((os.environ.get('HOST','127.0.0.1'),int(sys.argv[1])));s.sendall(b'99999999999\n');b=bytearray(1<<18);n=0;t=time.time()
while time.time()-t<float(sys.argv[2]):n+=s.recv_into(b)
print('download %.1f Mbit/s'%(n*8e-6/(time.time()-t)))
