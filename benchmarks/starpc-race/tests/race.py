"""One round of the race.  race.py COMMANDS OUT.tsv ROUND SERVER_CPUS LOAD_CPUS SECONDS LOAD_PROGRAM
Server order rotates by ROUND. Columns: round server method open 0, then what load.c prints (calls, calls/s, p50 us,
p99 us, errors, calls with warm-up), server cpu seconds, start ms, memory kB at start, memory kB after."""
import os
import re
import subprocess
import sys
import time

commands, out, rnd, server_cpus, load_cpus, seconds, load = sys.argv[1:8]
rnd = int(rnd)
wire = os.path.join(os.path.dirname(os.path.abspath(__file__)), "wire", "")
servers = [line.split("\t")[:2] for line in open(commands).read().splitlines()]
servers = servers[rnd % len(servers):] + servers[:rnd % len(servers)]
first, _, last = load_cpus.partition("-")
threads = str(int(last or first) - int(first) + 1)
CELLS = [("getitem", 1), ("getitem", 32), ("quote", 32), ("addup", 32), ("listitems", 32), ("lookup", 32)]


def tree(pid):
    found = [pid]
    for child in subprocess.run(["pgrep", "-P", str(pid)], capture_output=True, text=True).stdout.split():
        found += tree(int(child))
    return found


def cpu(pid):
    total = 0
    for p in tree(pid):
        fields = open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()
        total += int(fields[11]) + int(fields[12])
    return total / os.sysconf("SC_CLK_TCK")


def memory(pid):
    return sum(int(re.search(r"VmRSS:\s+(\d+)", open(f"/proc/{p}/status").read())[1]) for p in tree(pid))


with open(out, "a") as f:
    for name, command in servers:
        begun = time.perf_counter()
        p = subprocess.Popen(["taskset", "-c", server_cpus] + command.split(), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        host, port = p.stdout.readline().split()[1].split(":")
        started = (time.perf_counter() - begun) * 1000
        idle = memory(p.pid)
        for method, conns in CELLS:
            if method == "lookup":
                args = ["bidi", str(conns), seconds, wire + "lookup.start", threads, wire + "lookup.msg", wire + "lookup.want"]
            else:
                args = ["unary", str(conns), seconds, wire + method + ".req", threads, wire + method + ".want"]
            before = cpu(p.pid)
            r = subprocess.run(["taskset", "-c", load_cpus, load, host, port] + args, capture_output=True, text=True, check=True).stdout.split()
            f.write("\t".join(map(str, [rnd, name, method, conns, 0] + r + [round(cpu(p.pid) - before, 2), round(started, 1), idle, memory(p.pid)])) + "\n")
            f.flush()
        p.terminate()
        p.wait()
