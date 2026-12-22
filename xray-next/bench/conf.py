import json
U="b831381d-6324-4d53-ad4f-8cda48b30811"
T={"tcp":{"network":"tcp"},"hu":{"network":"httpupgrade","httpupgradeSettings":{"path":"/x","host":"a.com"}},
"ws":{"network":"ws","wsSettings":{"path":"/x","host":"a.com"}},
"hh":{"network":"tcp","tcpSettings":{"header":{"type":"http","request":{"path":["/"],"headers":{"Host":["a.com"]}}}}}}
names=list(T)
crt,key=open("c.pem").read().split("\n"),open("k.pem").read().split("\n")
def tls(s,srv):
    s=dict(s);s["security"]="tls"
    s["tlsSettings"]={"certificates":[{"certificate":crt,"key":key}]} if srv else {"serverName":"a.com","allowInsecure":True}
    return s
srv={"log":{"loglevel":"warning"},"inbounds":[],"outbounds":[{"protocol":"freedom"}]}
for i,k in enumerate(names):
    for t in (0,1):
        srv["inbounds"].append({"listen":"10.99.0.2","port":7000+i+10*t,"protocol":"vless","settings":{"clients":[{"id":U}],"decryption":"none"},"streamSettings":tls(T[k],1) if t else T[k]})
json.dump(srv,open("srv.json","w"))
def cli(base,name,addr="10.99.0.2"):
    c={"log":{"loglevel":"warning"},"inbounds":[],"outbounds":[],"routing":{"rules":[]}}
    for i,k in enumerate(names):
        for t in (0,1):
            p=i+10*t;tag="%s%d"%(k,t)
            c["inbounds"].append({"tag":"i"+tag,"listen":"127.0.0.1","port":base+p,"protocol":"dokodemo-door","settings":{"address":"127.0.0.1","port":9000,"network":"tcp"}})
            c["outbounds"].append({"tag":"o"+tag,"protocol":"vless","settings":{"vnext":[{"address":addr,"port":7000+p,"users":[{"id":U,"encryption":"none"}]}]},"streamSettings":tls(T[k],0) if t else T[k]})
            c["routing"]["rules"].append({"type":"field","inboundTag":["i"+tag],"outboundTag":"o"+tag})
    c["inbounds"].append({"tag":"socks","listen":"127.0.0.1","port":base+99,"protocol":"socks"})
    c["routing"]["rules"].append({"type":"field","inboundTag":["socks"],"outboundTag":"ohu0"})
    json.dump(c,open(name,"w"))
for n,b in (("old",20000),("new",21000)): cli(b,n+".json")
