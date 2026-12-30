"""Writes all.proto and its Omega copy handler, for check.py: every scalar type, single, repeated, packed or not, optional, oneof, map, nested, recursive."""
S="double float int64 uint64 int32 fixed64 fixed32 bool string bytes uint32 sfixed32 sfixed64 sint32 sint64".split()
F=[];n=1
def add(kind,ty,name,extra=""):
    global n
    F.append((kind,ty,name,n,extra));n+=1
for t in S:add("one",t,"o_"+t)
for t in S:add("rep",t,"r_"+t)
n=100;add("rep","uint32","u_uint32","unpacked");add("rep","sint64","u_sint64","unpacked")
for t in ("int32","string","bool","double"):add("opt",t,"p_"+t)
add("one","Color","color");add("rep","Color","colors");add("one","Sub","sub");add("rep","Sub","subs")
add("oneof","string","x_text");add("oneof","uint32","x_num");add("oneof","Sub","x_sub")
n=2000;add("map","string,sint32","ages");add("map","int32,Sub","by_id")
if __name__=="__main__":
    out=["// every type","syntax = 'proto3';","package t.all; option java_package = \"x.y\";","message All {","  enum Color { option allow_alias = false; RED = 0; BLUE = 5; NEG = -3; reserved 9, 10 to 12; }","  message Sub { int32 a = 1; string b = 2; Sub next = 3; .t.all.All.Color c = 4; }","  reserved 90 to 95; reserved \"old\";"]
    for k,t,nm,i,e in F:
        if k=="oneof":continue
        if k=="map":out.append(f"  map<{t.replace(',',', ')}> {nm} = {i};");continue
        out.append(f"  {dict(one='',rep='repeated ',opt='optional ')[k]}{t} {nm} = {i}{' [packed = false, deprecated = true]' if e else ''}; /* c */")
    out+=["  oneof choice {"]+[f"    {t} {nm} = {i};" for k,t,nm,i,e in F if k=="oneof"]+["  }","}","service Copier { rpc Copy(All) returns (t.all.All) { option deprecated = true; } }"]
    open("all.proto","w").write("\n".join(out)+"\n")
    h=["fn setup to void","end","","fn copy_sub o ulong n ulong d ulong to bool","  if gt d 40","    ret false","  end","  if not read_All_Sub o n","    ret false","  end",
       "  no = get in_All_Sub_next_o 0","  nn = get in_All_Sub_next_n 0","  has = get has_All_Sub_next 0","  c = get in_All_Sub_c 0","  put_All_Sub_a get in_All_Sub_a 0","  put_All_Sub_b_rx get in_All_Sub_b_o 0 get in_All_Sub_b_n 0",
       "  if ne has 0","    p = open_All_Sub_next","    if not copy_sub no nn add d 1","      ret false","    end","    sub_close p","  end","  put_All_Sub_c c","  ret true","end","","fn Copier_Copy i ulong to int"]
    def one(k,t,nm):
        f="All_"+nm;b=[]
        if t=="Sub":b=[f"p = open_{f}",f"if not copy_sub get in_{f}_o 0 get in_{f}_n 0 0","  ret -1","end","sub_close p"];return f"has_{f}",b
        b=[f"put_{f}_rx get in_{f}_o 0 get in_{f}_n 0"] if t in("string","bytes") else [f"put_{f} get in_{f} 0"]
        return (f"has_{f}" if k in("opt","oneof") else None),b
    for idx,(k,t,nm,i,e) in enumerate(F):
        f="All_"+nm
        if k in("one","opt","oneof"):
            g,b=one(k,t,nm)
            h+=([f"  if ne get {g} 0 0"]+["    "+x for x in b]+["  end"]) if g else ["  "+x for x in b]
        elif k=="rep":
            L=f"  for k ulong get in_{f}_c 0 bound 65536"
            if t=="Sub":h+=[L,f"    p = open_{f}",f"    if not copy_sub get in_{f}_o k get in_{f}_n k 0","      ret -1","    end","    sub_close p","  end"]
            elif t in("string","bytes"):h+=[L,f"    put_{f}_rx get in_{f}_o k get in_{f}_n k","  end"]
            elif e:h+=[L,f"    put_{f} get in_{f} k","  end"]
            else:h+=[f"  q{idx} = open_{f}",L,f"    add_{f} get in_{f} k","  end",f"  close_{f} q{idx}"]
        else:
            E="All_"+"".join(w.capitalize() for w in nm.split("_"))+"Entry"
            h+=[f"  for k ulong get in_{f}_c 0 bound 65536",f"    p = open_{f}",f"    if not read_{E} get in_{f}_o k get in_{f}_n k","      ret -1","    end"]
            if nm=="ages":h+=[f"    put_{E}_key_rx get in_{E}_key_o 0 get in_{E}_key_n 0",f"    put_{E}_value get in_{E}_value 0"]
            else:h+=[f"    put_{E}_key get in_{E}_key 0",f"    s = open_{E}_value",f"    if not copy_sub get in_{E}_value_o 0 get in_{E}_value_n 0 0","      ret -1","    end","    sub_close s"]
            h+=["    sub_close p","  end"]
    open("copy.om","w").write("\n".join(h+["  ret 0","end"])+"\n")
