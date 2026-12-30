"""Differential check of omega-proto against Google's protobuf runtime. Usage: check.py HOST:PORT CASES"""
import sys,os,random,struct,socket,math
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from gen import F
from google.protobuf import descriptor_pb2 as d,descriptor_pool,message_factory
T=d.FieldDescriptorProto;fp=d.FileDescriptorProto(name="all.proto",package="t.all",syntax="proto3");M=fp.message_type.add(name="All")
en=M.enum_type.add(name="Color");[en.value.add(name=a,number=b) for a,b in(("RED",0),("BLUE",5),("NEG",-3))]
sb=M.nested_type.add(name="Sub");sb.field.add(name="a",number=1,type=5,label=1);sb.field.add(name="b",number=2,type=9,label=1);sb.field.add(name="next",number=3,type=11,label=1,type_name=".t.all.All.Sub");sb.field.add(name="c",number=4,type=14,label=1,type_name=".t.all.All.Color")
def ty(f,t):
    if t in("Sub","Color"):f.type=11 if t=="Sub" else 14;f.type_name=".t.all.All."+t
    else:f.type=getattr(T,"TYPE_"+t.upper())
M.oneof_decl.add(name="choice")
for k,t,nm,i,e in F:
    f=M.field.add(name=nm,number=i,label=3 if k in("rep","map") else 1)
    if k=="map":
        E="".join(w.capitalize() for w in nm.split("_"))+"Entry";x=M.nested_type.add(name=E);x.options.map_entry=True;a,b=t.split(",")
        ty(x.field.add(name="key",number=1,label=1),a);ty(x.field.add(name="value",number=2,label=1),b);f.type=11;f.type_name=".t.all.All."+E;continue
    ty(f,t)
    if e:f.options.packed=False
    if k=="oneof":f.oneof_index=0
for f in M.field:
    if f.name.startswith("p_"):f.proto3_optional=True;f.oneof_index=len(M.oneof_decl);M.oneof_decl.add(name="_"+f.name)
pool=descriptor_pool.DescriptorPool();pool.Add(fp);All=message_factory.GetMessageClass(pool.FindMessageTypeByName("t.all.All"))
R=random.Random(11)
def val(t):
    ed=R.random()<.4
    def I(lo,hi):return R.choice([lo,hi,0,1,127,128,max(lo,-1),max(lo,-128)]) if ed else R.randint(lo,hi)
    if t in("int32","sint32","sfixed32"):return I(-2**31,2**31-1)
    if t in("int64","sint64","sfixed64"):return I(-2**63,2**63-1)
    if t in("uint32","fixed32"):return I(0,2**32-1)
    if t in("uint64","fixed64"):return I(0,2**64-1)
    if t=="bool":return R.random()<.5
    if t=="double":return R.choice([0.0,-0.0,1.5,math.inf,-math.inf,5e-324,R.gauss(0,1e9)])
    if t=="float":return struct.unpack("f",struct.pack("f",R.choice([0.0,-0.0,1.5,math.inf,1e-45,R.gauss(0,1e3)])))[0]
    if t=="string":return "".join(R.choice(["a","z"," ","é","€","😀","\0","\ud7ff","\U0010ffff"]) for _ in range(R.choice([0,1,3,20,200])))
    if t=="bytes":return R.randbytes(R.choice([0,1,5,127,128,300]))
    if t=="Color":return R.choice([0,5,-3,77])
def fill(s,dp=0):
    if R.random()<.8:s.a=val("int32")
    if R.random()<.5:s.b=val("string")
    if R.random()<.3:s.c=val("Color")
    if dp<5 and R.random()<.4:s.next.SetInParent();fill(s.next,dp+1)
def make():
    m=All();p=R.random()
    for k,t,nm,i,e in F:
        if R.random()>p:continue
        if k=="oneof":
            if R.random()<.5:continue
        if k=="map":
            for _ in range(R.randint(0,1)):   # one entry: the order of more is not fixed
                if nm=="ages":m.ages[val("string")]=val("sint32")
                else:fill(m.by_id[val("int32")])
        elif k=="rep":
            for _ in range(R.choice([0,1,2,40])):
                if t=="Sub":fill(getattr(m,nm).add())
                else:getattr(m,nm).append(val(t))
        elif t=="Sub":getattr(m,nm).SetInParent();fill(getattr(m,nm))
        else:setattr(m,nm,val(t))
    return m
def v(n):
    o=b""
    while n>127:o+=bytes([n&127|128]);n>>=7
    return o+bytes([n])
L=lambda t,b:v(t<<3|2)+v(len(b))+b
h,p=sys.argv[1].split(":")
def call(b):
    s=socket.create_connection((h,int(p)));s.settimeout(10)
    q=L(1,L(1,b"t.all.Copier")+L(2,b"Copy")+(L(3,b) if b else b"\x20\x01"));s.sendall(struct.pack("<I",len(q))+q);r=b""
    while c:=s.recv(1<<20):r+=c
    s.close();i=0;out=None
    while i<len(r):
        n=struct.unpack_from("<I",r,i)[0];f=r[i+4:i+4+n];i+=4+n
        if b"\x18\x01\x22" in f[:8]:return "ERR"
        if f[:2]==b"\x12\x02":
            if f[2]==0x10:out=b""
            continue
        j=1
        while f[j]&128:j+=1
        j+=2
        while f[j]&128:j+=1
        out=f[j+1:]
    return out
same=diff=0;acc=rej=split=0;N=int(sys.argv[2])
for n in range(N):
    m=make();b=m.SerializeToString(deterministic=True);r=call(b)
    if r==b:same+=1
    else:
        diff+=1
        if diff<4:
            print("DIFF",len(b),"ERR" if r=="ERR" else r and len(r))
            if r not in("ERR",None):
                x=All();x.ParseFromString(r);print([f.name for f,_ in m.ListFields() if getattr(m,f.name)!=getattr(x,f.name)])
    if b:
        z=bytearray(b)
        for _ in range(R.randint(1,3)):z[R.randrange(len(z))]=R.randrange(256)
        z=bytes(z[:R.choice([len(z),R.randint(0,len(z))])])
        if not z:continue
        try:x=All();x.ParseFromString(z);want=x
        except Exception:want=None
        r=call(z)
        if want is None and r=="ERR":rej+=1
        elif want is not None and r not in("ERR",None):
            x=All();x.ParseFromString(r);want.DiscardUnknownFields()
            if x.SerializeToString(deterministic=True)==want.SerializeToString(deterministic=True):acc+=1
            else:
                split+=1
                if split<6:print("VALUE",z.hex()[:200])
        else:
            split+=1
            if split<6:print("SPLIT google",want is not None,"omega",r!="ERR",len(z),z.hex()[:300])
print(f"valid messages: {same} byte-identical, {diff} different; damaged messages: {acc} accepted alike with equal values, {rej} refused alike, {split} disagreements")
sys.exit(diff+split>0)
