# holdacks.py <port>: makes the running 3.16 kernel hold ACKs for 64 segments, like tcp_delack_seg=60 on Qualcomm's
# (two "cmp diff, rcv_mss" become "cmp diff, rcv_mss, lsl #6"), through qemu's gdb port
import socket,sys
s=socket.create_connection(('127.0.0.1',int(sys.argv[1])));s.settimeout(10)
def cmd(c):
    s.sendall(b'$'+c+b'#%02x'%(sum(c)&255));b=b''
    while b.count(b'#')<1 or len(b)-b.rindex(b'#')<3:b+=s.recv(999)
    s.sendall(b'+');return b[b.index(b'$')+1:b.rindex(b'#')]
cmd(b'?')
for a,old,new in ((0xc0542cf4,'020051e1','020351e1'),(0xc0545ee0,'020053e1','020353e1')):
    assert cmd(b'm%x,4'%a).decode()==old
    assert cmd(b'M%x,4:%s'%(a,new.encode()))==b'OK';assert cmd(b'm%x,4'%a).decode()==new
cmd(b'D');print('patched')
