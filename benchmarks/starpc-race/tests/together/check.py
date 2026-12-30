"""Many callers add to one number that every worker shares: the total must come out exact, and no two calls may be told
the same total. Usage: together.py HOST:PORT WORKERS [SECONDS]"""
import multiprocessing as mp, socket, sys, time


def varint(n):
    out = b""
    while n > 127:
        out += bytes([n & 127 | 128])
        n >>= 7
    return out + bytes([n])


def field(tag, body):
    return bytes([tag]) + varint(len(body)) + body


def call(address, times):
    start = field(0x0A, field(0x0A, b"tally.Tally") + field(0x12, b"Add") + field(0x1A, b"\x08" + varint(times)))
    s = socket.create_connection(address)
    s.sendall(len(start).to_bytes(4, "little") + start)
    got = b""
    while True:
        part = s.recv(4096)
        if not part:
            break
        got += part
    s.close()
    values, at = [], got.index(b"\x08", 6)   # the reply's data: field 1 total, field 2 worker
    for _ in range(2):
        at += 1
        v = shift = 0
        while True:
            v |= (got[at] & 127) << shift
            shift += 7
            at += 1
            if got[at - 1] < 128:
                break
        values.append(v)
    return values


def caller(address, until, q):
    seen, workers = [], set()
    while time.time() < until:
        total, worker = call(address, 50)
        seen.append(total)
        workers.add(worker)
    q.put((seen, workers))


if __name__ == "__main__":
    host, port = sys.argv[1].split(":")
    address, want, seconds = (host, int(port)), int(sys.argv[2]), float(sys.argv[3]) if len(sys.argv) > 3 else 2
    q, until = mp.Queue(), time.time() + seconds
    ps = [mp.Process(target=caller, args=(address, until, q)) for _ in range(6)]
    for p in ps:
        p.start()
    seen, workers = [], set()
    for _ in ps:
        a, b = q.get()
        seen += a
        workers |= b
    for p in ps:
        p.join()
    calls, total = len(seen), call(address, 1)[0]
    ok = total == calls * 50 + 1 and len(set(seen)) == calls and len(workers) == want
    print(f"{'PASS' if ok else 'FAIL'} {calls} calls on {len(workers)} workers added to one shared number: total {total}, "
          f"exact would be {calls * 50 + 1}, {calls - len(set(seen))} repeated")
    sys.exit(not ok)
