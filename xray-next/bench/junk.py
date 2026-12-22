import socket,threading,random,os,json
ports=[i['port'] for i in json.load(open('srv.json'))['inbounds']]
def h(c):
    try:
        c.settimeout(1);r=c.recv(4096);k=random.random()
        if k<.2:c.close();return
        up=b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
        if b'Sec-WebSocket-Key: ' in r:
            import hashlib,base64
            key=r.split(b'Sec-WebSocket-Key: ')[1].split(b'\r\n')[0]
            up+=b'Sec-WebSocket-Accept: '+base64.b64encode(hashlib.sha1(key+b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())+b'\r\n'
        if k<.8:c.sendall(up+b'\r\n'+os.urandom(random.choice([1,2,9,300,5000])))
        else:c.sendall(os.urandom(300))
        c.close()
    except OSError:pass
def l(p):
    s=socket.create_server(('0.0.0.0',p))
    while 1:threading.Thread(target=h,args=(s.accept()[0],),daemon=True).start()
for p in ports:threading.Thread(target=l,args=(p,)).start()
