import sys,struct,bisect,difflib
def dis(d,f):
    b=open(d+'/k.bin','rb').read();base=struct.unpack('<I',b[:4])[0];b=b[4:]
    L=[l.split() for l in open(d+'/k.syms')];A=sorted({int(x[0],16) for x in L});N={}
    for x in L:N.setdefault(int(x[0],16),[]).append(x[2])
    a=[int(x[0],16) for x in L if x[2]==f][0];e=A[bisect.bisect_right(A,a)];r=[]
    for i in range(a,e,4):
        w=struct.unpack_from('<I',b,i-base)[0]
        if 0xc0000000<=w<0xc2000000:
            k=A[bisect.bisect_right(A,w)-1];r.append('%x %s %x %x'%(i-a,N[k],w-k,k))
        elif (w>>25)&7==5 and w>>28!=15: t=(i+8+(((w&0xffffff)^0x800000)-0x800000)*4)&0xffffffff;k=A[bisect.bisect_right(A,t)-1];r.append('%x br %s %x'%(i-a,N[k],t-k))
        else: r.append('%x %08x'%(i-a,w))
    return r
for f in sys.argv[3:]: print('==',f);print('\n'.join(l for l in difflib.unified_diff(dis(sys.argv[1],f),dis(sys.argv[2],f),n=0,lineterm='')))
