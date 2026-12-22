# makes old.dns.json and new.dns.json (for updns.sh) from old.json and new.json
import json
for n,p in(('old',20000),('new',21000)):
    c=json.load(open(n+'.json'))
    door=lambda tag,port,to,net,**k:{"tag":tag,"listen":"127.0.0.1","port":port,"protocol":"dokodemo-door","settings":dict(address="127.0.0.1",port=to,network=net,**k)}
    c['inbounds']+=[door("dns",p+53,53,"udp",userLevel=1),door("pg",p+54,9000,"tcp")]
    c['policy']={"levels":{"0":{"connIdle":300},"1":{"connIdle":10}}}
    o=dict([x for x in c['outbounds'] if x['tag']=='ohu0'][0],tag='page',mux={"enabled":True,"concurrency":-1,"xudpConcurrency":8,"xudpProxyUDP443":"skip"})
    c['outbounds'].append(o)
    c['routing']['rules'].insert(0,{"type":"field","inboundTag":["dns","pg"],"outboundTag":"page"})
    json.dump(c,open(n+'.dns.json','w'))
