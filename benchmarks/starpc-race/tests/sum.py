"""Medians of a race file. Usage: sum.py RACE.tsv"""
import sys,statistics as s,collections as c
d=c.defaultdict(list)
for l in open(sys.argv[1]):
    r=l.split();d[(r[2],int(r[3]),int(r[4]),r[1])].append([float(x) for x in r[5:]])
last=None
for k in sorted(d,key=lambda k:(k[:3],-s.median(x[1] for x in d[k]))):
    v=d[k];m=lambda i:s.median(x[i] for x in v);cpu=s.median(x[6]*1e6/max(1,x[5]) for x in v)
    if k[:3]!=last:last=k[:3];print(f"\n{k[0]} open={k[1]}  (median of {len(v)})")
    print(f"  {k[3]:11} {m(1):>9.0f}/s [{min(x[1] for x in v):.0f}-{max(x[1] for x in v):.0f}]  p50 {m(2):8.1f}us p99 {m(3):8.1f}us  server cpu {cpu:6.1f}us/call  errors {sum(x[4] for x in v):.0f}")
print("\nstart ms / memory kB at start / after")
for n in dict.fromkeys(k[3] for k in d):
    v=[x for k in d if k[3]==n for x in d[k]];print(f"  {n:11} {s.median(x[7] for x in v):7.1f} {s.median(x[8] for x in v):8.0f} {max(x[9] for x in v):8.0f}")
