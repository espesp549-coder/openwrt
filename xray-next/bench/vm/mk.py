import os,gzip
o=bytearray();ino=0
def e(name,mode,data=b'',maj=0,mn=0):
    global ino;ino+=1;n=name.encode()+b'\0'
    o.extend(b'070701'+b''.join(b'%08x'%x for x in(ino,mode,0,0,1,0,len(data),0,0,maj,mn,len(n),0))+n)
    o.extend(b'\0'*(-len(o)%4));o.extend(data);o.extend(b'\0'*(-len(o)%4))
e('dev',0o40755);e('dev/console',0o20600,b'',5,1)
for d,ds,fs in os.walk('r'):
    rel=os.path.relpath(d,'r')
    if rel not in('.','dev'):e(rel,0o40755)
    for f in fs:
        p=os.path.join(d,f);e(os.path.relpath(p,'r'),0o100755,open(p,'rb').read())
e('TRAILER!!!',0);gzip.open('rd.gz','wb',1).write(bytes(o))
