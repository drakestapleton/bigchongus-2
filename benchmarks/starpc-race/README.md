<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (c) 2026 Drake Stapleton -->
# starpc race

[starpc](https://github.com/aperturerobotics/starpc) is Aperture Robotics' system for calling programs across Go, TypeScript,
Rust, C++, Python and Blood. This folder speaks its wire format in pure Omega, checks it against all six, and races it.

- `src/proto.om`: reads a `.proto` file and writes Omega server or client code.
- `src/wire.om`, `src/serve.om`, `src/dial.om`: the message format, the server and the client.
- `shop/`: a five-method service. `starpc/` holds the same service in the other languages, on starpc's own libraries.
- `echo/`: starpc's echo test service, used for the hostile input checks.
- `check.sh`: tests the Omega side alone, with no download.
- `vs-starpc.sh`: downloads starpc, builds every language it can, compares every reply byte, runs every client against every
  server, then races.

## Build and run

From the repository root, on Linux:

    sh seed/omega-from-seed.sh
    bash benchmarks/starpc-race/check.sh
    bash benchmarks/starpc-race/vs-starpc.sh

`LANGS="go rust"` builds only those. `RACE=0` stops after the checks. A language whose tools are missing is `NOT_RUN`. The builds
download each language's packages, as starpc's own do.

The race opens tens of thousands of connections a second, enough to fill the kernel's connection table and cut off other
programs on the same machine. So it runs in a private network, made with `unshare` or `bwrap` and no admin rights. Without
one the race is `NOT_RUN` (exit 75), unless the kernel keeps no such table. Any call error makes the race fail.

For your own service, run `omega-proto server < my.proto > my.gen.om`, write one Omega function for each call, and compile
`wire.om`, `my.gen.om`, your file and `serve.om` together. `shop/shop_server.om` shows every kind of call.

## Checked

2026-12-30, x86-64, starpc commit `3c2f9e66`, every language built from a fresh download:

- **Reply bytes:** PASS. Omega and all six starpc servers send exactly the same bytes for all five methods.
- **Shared memory:** PASS. The total is exact with four workers, and a missing lock is caught.
- **Pairings:** PASS, 49 of 49, 13 of them with Omega.
- **Hostile and large input:** PASS, 38 of 38 (9.9 MB messages, slow readers, 4,000 damaged calls, 900 open calls).
- **Every protobuf type:** PASS. 1,000 random messages came back identical to Google's library, and damaged ones were accepted or
  refused exactly as it does.
- **Negative control:** PASS. One changed expected byte is caught.
- **ARM64:** PASS on 2026-12-31 (UTC), on a DGX Spark, against Go and Rust only: `check.sh`, every reply byte, 9 of 9 pairings,
  and a race with 0 errors. The machine was busy with other work, so I give no ARM64 speeds. The other four languages are
  `NOT_RUN` there.

A pairing between two starpc programs can fail now and then. The script prints it and does not count it against Omega.

## Measured

2026-12-30 (UTC), a 4-core cloud Xeon at 2.30 GHz, loopback TCP, 32 calls open, median of 9 rounds of 0.8 s, server order rotated. One
C program drives every server and compares every reply; there were 0 wrong replies. Every server builds the same 10,000-item
table and runs the same handlers. Omega is built with the compiler from this repository's seed. Release builds everywhere:
Go 1.27.5, Rust 1.100.1, Blood 0.0.26, C++ with CMake's Release setting, Node 22.24, Python 3.11.

**Server on one core,** calls a second (messages a second for Lookup):

| Method | Omega | Go | Rust | C++ | Blood | Python | TypeScript |
| --- | --- | --- | --- | --- | --- | --- | --- |
| GetItem | **115,369** | 33,138 | 36,446 | 16,866 | 8,370 | 5,625 | 2,502 |
| Quote, 10 nested lines | **105,258** | 28,908 | 34,802 | 12,179 | 7,760 | 5,025 | 2,542 |
| AddUp, 20 requests streamed in | **90,896** | 27,300 | 17,706 | 13,294 | 6,050 | 2,475 | 2,146 |
| ListItems, 100 replies streamed out | **19,661** | 2,966 | 2,434 | 2,359 | 2,178 | 375 | 296 |
| Lookup, two-way messages | **189,279** | 98,352 | 63,918 | 58,530 | 25,595 | 23,641 | 15,446 |

**Server on two cores:**

| Method | Omega | Go | Rust | C++ | Blood | Python | TypeScript |
| --- | --- | --- | --- | --- | --- | --- | --- |
| GetItem | **99,024** | 53,350 | 63,290 | 14,559 | 12,821 | 5,880 | 3,958 |
| Quote | **100,479** | 45,829 | 54,549 | 15,000 | 11,760 | 5,520 | 3,504 |
| AddUp | **102,522** | 44,596 | 31,388 | 14,831 | 11,026 | 2,600 | 2,504 |
| ListItems | **33,609** | 5,456 | 4,415 | 4,024 | 2,812 | 360 | 292 |
| Lookup | **383,890** | 157,568 | 140,761 | 152,058 | 41,301 | 23,578 | 16,304 |

**Reply times under load,** server on one core, middle and slowest 1%, in microseconds:

| Method | Omega | Go | Rust | C++ |
| --- | --- | --- | --- | --- |
| GetItem | **234** / **803** | 882 / 1,716 | 814 / 1,321 | 405 / 2,728 |
| Quote | 258 / **817** | 986 / 2,020 | 864 / 1,428 | **165** / 19,861 |
| AddUp | 292 / **926** | 1,054 / 2,116 | 1,673 / 2,705 | **127** / 40,013 |
| ListItems | 1,479 / **2,143** | 9,528 / 17,342 | 12,316 / 23,291 | **692** / over 100,000 |
| Lookup | **150** / **390** | 293 / 704 | 465 / 806 | 523 / 1,185 |

**One GetItem at a time, and memory,** server on one core:

| | Omega | Go | Rust | C++ | Blood | Python | TypeScript |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Middle reply time | 25 us | 65 us | 55 us | 52 us | 89 us | 228 us | 373 us |
| Memory at start | 1.4 MB | 8.2 MB | 6.2 MB | 8.7 MB | 5.5 MB | 32 MB | 59 MB |
| Memory after the race | 2.0 MB | 14 MB | 7.3 MB | 73 MB | 32 MB | 34 MB | 130 MB |

How to read it:

- **Omega finishes the most calls on every method,** on one core and on two.
- **C++ still has the quicker middle reply on some methods:** Quote, AddUp and ListItems on one core, and GetItem, Quote and
  AddUp on two. It serves a few callers at once and leaves the rest waiting, so its slowest 1% wait about 20
  milliseconds or more there, and it finishes far fewer calls. Serving the newest callers first brought Omega close to it or
  past it, but cost 15 to 20% of Omega's speed. I kept the speed.
- **The second core adds little to Omega's single calls.** GetItem was slower than on one core. The callers have only two
  cores left in that race, and in short tests one Omega worker was as fast as two, so the callers are probably the limit.
- **Omega looks for work before it sleeps,** for up to a tenth of a millisecond. An idle server uses no processor time. With one
  caller at a time on two cores, though, it uses more processor time for each call than Rust (71 against 51 us).
- **Two-way messages gain most from answering together.** The server times its own sends to learn which calls share a receiver,
  and answers those back to back. My race program has three caller threads with about 11 calls each. In short tests with
  one caller thread and 32 calls, my first version was about 20% faster than this one, and both beat Go.
- **ListItems is a design difference.** Omega gathers a stream's replies into one send. starpc sends each one by itself.
- **starpc does more.** Its libraries carry features this folder lacks, listed below.
- **I wrote the Shop programs for the other languages,** on starpc's libraries. Its authors might write faster ones. The Rust
  server, for one, starts a task for each connection.
- **It is a shared cloud machine.** Medians moved by up to about 30% between runs. Every range and delay is in `results/`.

## How the Omega server uses its cores

It starts one worker for each core it may use. The workers are set up alike before the first call, then each owns the calls the
system hands it and never passes a message to another. Memory they do share is 65,536 words, reached with `shared_get` and
`shared_put`. `hold` and `let_go` are a spin lock around them. `tests/together/` has four workers add to one number: the total
comes out exact, and with the lock taken out the same check fails.

## What is missing

- WebSocket, many calls over one connection, streams inside streams, and telling a handler that its caller has gone.
- In `.proto` files: proto2, groups, extensions, and imports other than `google/protobuf/empty.proto`. A repeated field holds
  up to 65,536 values.
- A handler that traps ends the whole server process, and a handler must not block.
- Each worker holds up to 1,023 open calls. Shared words are plain numbers: anything bigger is up to the handler.
- A real network and macOS are `NOT_RUN`. ARM64 speeds are not published yet. The speed of the Omega client was not measured.

## Credits and licences

- **starpc** is by Christian Stewart and Aperture Robotics, MIT. Its notice is in `NOTICE`.
- **Blood** is by Anomaly (https://github.com/anomalyco/blood), MIT. The Blood message code came from its `bproto` tool.
- The code in this folder is MIT, copyright 2026 Drake Stapleton.

Atlas, at the direction of Drake Stapleton
