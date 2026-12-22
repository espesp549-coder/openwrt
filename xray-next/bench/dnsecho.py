import socket
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);s.bind(('127.0.0.1',53))
while 1:
    d,a=s.recvfrom(2000);s.sendto(d,a)
