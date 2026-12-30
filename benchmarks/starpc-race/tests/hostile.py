"""Hostile and large input against one starpc echo server. Usage: hostile.py HOST:PORT"""
import socket,struct,sys,random,time,os
h,p=sys.argv[1].split(":");A=(h,int(p));random.seed(5)
def v(n):
    o=b""
    while n>127:o+=bytes([n&127|128]);n>>=7
    return o+bytes([n])
L=lambda t,b:v(t<<3|2)+v(len(b))+b
fr=lambda b:struct.pack("<I",len(b))+b
start=lambda m,data=None,zero=False:fr(L(1,L(1,b"echo.Echoer")+L(2,m)+(L(3,data) if data else b"")+(b"\x20\x01" if zero else b"")))
data=lambda d:fr(L(2,L(1,d)))
END=fr(b"\x12\x02\x18\x01");CAN=fr(b"\x18\x01");msg=lambda b:L(1,b)
def conn():
    s=socket.create_connection(A);s.settimeout(20);s.setsockopt(6,1,1);return s
def alltill(s):
    o=bytearray()
    try:
        while True:
            c=s.recv(1<<20)
            if not c:break
            o+=c
    except (ConnectionResetError,):pass
    return bytes(o)
def frames(b):
    r=[];i=0
    while i+4<=len(b):
        n=struct.unpack_from("<I",b,i)[0];r.append(b[i+4:i+4+n]);i+=4+n
    assert i==len(b),(i,len(b));return r
def call(*parts):
    s=conn()
    for x in parts:s.sendall(x)
    r=alltill(s);s.close();return frames(r)
D=lambda b:L(2,L(1,msg(b)));DONE=b"\x12\x02\x18\x01"
ok=0;bad=[]
def t(n,c):
    global ok
    if c:ok+=1
    else:bad.append(n)
def isecho(r,b):return r in ([D(b),DONE],)
body=b"x"*46
t("unary",isecho(call(start(b"Echo",msg(body))),body))
s=conn();w=start(b"Echo",msg(body))
for c in w:s.sendall(bytes([c]));time.sleep(.0005)
t("byte at a time",isecho(frames(alltill(s)),body))
t("unary, message later",isecho(call(start(b"Echo"),data(msg(body))),body))
r=call(start(b"Echo",zero=True));t("empty message",r[-1]==DONE and len(r)==2 and r[0] in(b"\x12\x02\x10\x01",))
for n in (1,127,128,16300,16383,16384,16385,65536,1<<20,9_900_000):
    b=os.urandom(1)*0+bytes([65+n%7])*n
    t(f"echo {n}",isecho(call(start(b"Echo",msg(b))),b))
    r=call(start(b"EchoServerStream",msg(b)));t(f"stream5 {n}",r==[D(b)]*5+[DONE])
many=[bytes([97+i%26])*random.choice([1,5,50,200,3000]) for i in range(3000)]
s=conn();import threading
wire=start(b"EchoBidiStream")+b"".join(data(msg(m)) for m in many)+END
th=threading.Thread(target=lambda:s.sendall(wire));th.start();r=frames(alltill(s));th.join()
t("pipelined bidi",r==[D(b"hello from server")]+[D(m) for m in many]+[DONE])
s=conn();s.setsockopt(1,8,4096);th=threading.Thread(target=lambda:s.sendall(wire));th.start();time.sleep(1);r=frames(alltill(s));th.join()
t("slow reader bidi",r==[D(b"hello from server")]+[D(m) for m in many]+[DONE])
mix=[b"a"*10,b"b"*200000,b"c"*3,b"d"*2_000_000,b"e"]
r=call(start(b"EchoBidiStream"),*[data(msg(m)) for m in mix],END);t("bidi small to large",r==[D(b"hello from server")]+[D(m) for m in mix]+[DONE])
def iserr(r):return len(r)>=1 and r[-1][0]==0x12 and b"\x22" in r[-1]
t("unknown method error",iserr(call(start(b"Nope",msg(body)))))
t("bad inner message is refused",(lambda r:iserr(r) or r==[])(call(start(b"Echo",b"\x0a\x7fabc"))))
def closes(b):
    s=conn();s.settimeout(3)
    try:s.sendall(b);x=alltill(s);return True
    except socket.timeout:return False
    except OSError:return True
t("zero length",closes(b"\0\0\0\0"));t("huge length",closes(b"\xff\xff\xff\xff"));t("over 10 MB",closes(struct.pack("<I",10_000_001)))
t("cancel",closes(start(b"EchoBidiStream")+CAN));t("no service",closes(fr(L(1,L(2,b"Echo")))))
t("group wire type",closes(fr(b"\x0b\x0c")));t("endless varint",closes(fr(b"\x0a"+b"\xff"*30)))
g=start(b"Echo",msg(body));n=0
for i in range(4000):
    b=bytearray(g if i%2 else g+data(msg(body))+END)
    for _ in range(random.randint(1,4)):b[random.randrange(4,len(b))]=random.randrange(256)
    s=conn()
    try:s.sendall(b[:random.randint(5,len(b))]);s.shutdown(1);alltill(s)
    except OSError:pass
    s.close();n+=1
t("alive after 4000 damaged calls",isecho(call(start(b"Echo",msg(body))),body))
cs=[conn() for _ in range(900)]
for c in cs:c.sendall(start(b"EchoBidiStream"))
for i,c in enumerate(cs):c.sendall(data(msg(b"n%d"%i))+END)
t("900 calls open at once",all(frames(alltill(c))==[D(b"hello from server"),D(b"n%d"%i),DONE] for i,c in enumerate(cs)))
print(f"{'PASS' if not bad else 'FAIL'} hostile and large input: {ok} ok, {len(bad)} bad",*bad)
sys.exit(bool(bad))
