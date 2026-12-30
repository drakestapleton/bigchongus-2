"""Checks that a Shop server returns exactly the bytes in wire/. Standard library only.
Usage: wire_check.py NAME HOST:PORT [WIRE_DIR]. Exits 0 only when every byte matches.
A .want file ends with the frame that completes the call; lookup.want is one reply frame."""
import os
import socket
import sys

COMPLETE = bytes.fromhex("0400000012021801")
name = sys.argv[1]
host, port = sys.argv[2].rsplit(":", 1)
wire = sys.argv[3] if len(sys.argv) > 3 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "wire")


def load(part):
    with open(os.path.join(wire, part), "rb") as f:
        return f.read()


def receive(sock, size):
    """Read until size bytes, the end of the input or two silent seconds."""
    got = b""
    sock.settimeout(2)
    try:
        while len(got) < size and (chunk := sock.recv(65536)):
            got += chunk
    except OSError:
        pass
    return got


def extra(sock):
    """Bytes sent after the reply was complete. There should be none."""
    sock.settimeout(0.5)
    try:
        return sock.recv(65536)
    except OSError:
        return b""


bad = 0
for call in ("getitem", "quote", "listitems", "addup"):
    with socket.create_connection((host, int(port))) as s:
        s.sendall(load(call + ".req"))
        want = load(call + ".want")
        same = receive(s, len(want)) == want and not extra(s)
    print(f"{'PASS' if same else 'FAIL'} {name} {call}: {len(want)} reply bytes")
    bad += not same
with socket.create_connection((host, int(port))) as s:
    want = load("lookup.want")
    s.sendall(load("lookup.start"))
    same = True
    for _ in range(3):
        s.sendall(load("lookup.msg"))
        same = receive(s, len(want)) == want and same
    s.sendall(COMPLETE)
    same = receive(s, 8) == COMPLETE and not extra(s) and same
print(f"{'PASS' if same else 'FAIL'} {name} lookup: 3 replies of {len(want)} bytes")
sys.exit(bad + (not same) > 0)
