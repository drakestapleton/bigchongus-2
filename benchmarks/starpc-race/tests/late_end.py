"""Ask for a 100-item stream and send the caller's own completion just after, as starpc's clients do.
Count calls whose reply is cut off. Usage: late_end.py HOST:PORT CALLS"""
import socket,sys,os,time
W=os.path.join(os.path.dirname(os.path.abspath(__file__)),"wire")
q=open(W+"/listitems.req","rb").read();w=open(W+"/listitems.want","rb").read();end=bytes.fromhex("0400000012021801")
want=w
h,p=sys.argv[1].split(":");cut=reset=0;N=int(sys.argv[2])
for i in range(N):
    s=socket.create_connection((h,int(p)));s.setsockopt(6,1,1);s.sendall(q)
    t=time.perf_counter()+(i%200)*6e-6
    while time.perf_counter()<t:pass
    got=b""
    try:s.sendall(end)
    except OSError:pass   # the server may have closed already: what it sent must still arrive
    try:
        while len(got)<len(want):
            c=s.recv(65536)
            if not c:break
            got+=c
    except OSError:reset+=1
    cut+=got!=want;s.close()
print(f"{cut} of {N} replies cut off, {reset} connection resets")
sys.exit(cut>0)
