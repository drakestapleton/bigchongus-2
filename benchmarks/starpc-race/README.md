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

For your own service, run `omega-proto server < my.proto > my.gen.om`, write one Omega function for each call, and compile
`wire.om`, `my.gen.om`, your file and `serve.om` together. `shop/shop_server.om` shows every kind of call.

## Checked

2026-12-30, x86-64, starpc commit `3c2f9e66`, every language built from a fresh download:

- **Reply bytes:** PASS. Omega and all six starpc servers send exactly the same bytes for all five methods.
- **Pairings:** PASS, 49 of 49, 13 of them with Omega.
- **Hostile and large input:** PASS, 38 of 38 (9.9 MB messages, slow readers, 4,000 damaged calls, 900 open calls).
- **Every protobuf type:** PASS. 1,000 random messages came back identical to Google's library, and damaged ones were accepted or
  refused exactly as it does.
- **Negative control:** PASS. One changed expected byte is caught.
- **ARM64:** NOT_RUN. It compiles for ARM64, but nobody has run it there.

A pairing between two starpc programs can fail now and then. The script prints it and does not count it against Omega.

## Measured

2026-12-30 (UTC), a 4-core cloud Xeon at 2.30 GHz, loopback TCP, 32 calls open, median of 9 rounds of 0.8 s, server order rotated. One
C program drives every server and compares every reply; there were 0 wrong replies. Every server builds the same 10,000-item
table and runs the same handlers. Omega is built with the compiler from this repository's seed. Release builds everywhere:
Go 1.27.5, Rust 1.100.1, Blood 0.0.26, C++ with CMake's Release setting, Node 22.24, Python 3.11.

**Server on one core,** calls a second (messages a second for Lookup):

| Method | Omega | Go | Rust | C++ | Blood | Python | TypeScript |
| --- | --- | --- | --- | --- | --- | --- | --- |
| GetItem | **63,519** | 32,724 | 32,992 | 14,755 | 7,424 | 5,625 | 2,362 |
| Quote, 10 nested lines | **57,602** | 27,610 | 32,710 | 12,496 | 7,356 | 5,175 | 2,256 |
| AddUp, 20 requests streamed in | **55,950** | 26,400 | 17,602 | 11,932 | 6,194 | 2,358 | 1,825 |
| ListItems, 100 replies streamed out | **19,308** | 3,366 | 2,209 | 2,240 | 1,945 | 406 | 274 |
| Lookup, two-way messages | 82,719 | **94,401** | 64,631 | 57,660 | 25,422 | 24,679 | 14,449 |

**Server on two cores:**

| Method | Omega | Omega, 2 processes | Go | Rust | C++ | Blood | Python | TypeScript |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| GetItem | **79,566** | 62,424 | 49,806 | 46,020 | 13,319 | 11,071 | 5,522 | 3,018 |
| Quote | **74,542** | 66,910 | 41,865 | 49,664 | 12,330 | 11,639 | 4,664 | 2,680 |
| AddUp | 68,268 | **69,855** | 40,759 | 30,195 | 13,070 | 8,780 | 2,160 | 1,949 |
| ListItems | 18,492 | **33,625** | 5,711 | 4,379 | 3,830 | 2,518 | 360 | 232 |
| Lookup | 87,169 | **358,490** | 143,028 | 127,854 | 129,520 | 38,308 | 22,752 | 12,071 |

**One GetItem at a time, and memory,** server on one core:

| | Omega | Go | Rust | C++ | Blood | Python | TypeScript |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Middle reply time | 36 us | 65 us | 58 us | 48 us | 88 us | 228 us | 397 us |
| Memory at start | 1.3 MB | 8.4 MB | 6.2 MB | 8.6 MB | 5.6 MB | 32 MB | 59 MB |
| Memory after the race | 2.0 MB | 14 MB | 7.3 MB | 68 MB | 32 MB | 34 MB | 131 MB |

How to read it:

- **Go wins two-way messages on one core,** by about 14%, though the ranges overlap.
- **On two cores a single Omega process loses two-way messages** to Go, Rust and C++, because it runs on one core. Two Omega
  processes win it, but they share no memory, and the others do.
- **ListItems is a design difference.** Omega gathers a stream's replies into one send. starpc sends each one by itself.
- **Under load, C++ answers its middle single call sooner** than Omega (433 against 460 us for GetItem on one core), but its
  slowest 1% wait far longer and it finishes fewer calls.
- **starpc does more.** Its libraries carry features this folder lacks, listed below.
- **We wrote the Shop programs for the other languages,** on starpc's libraries. Its authors might write faster ones. The Rust
  server, for one, starts a task for each connection.
- **It is a shared cloud machine.** Medians moved by up to about 30% between runs. Every range and delay is in `results/`.

## What is missing

- WebSocket, many calls over one connection, streams inside streams, and telling a handler that its caller has gone.
- In `.proto` files: proto2, groups, extensions, and imports other than `google/protobuf/empty.proto`. A repeated field holds
  up to 65,536 values.
- A handler that traps ends the whole server process, and a handler must not block.
- One process holds up to 1,023 open calls.
- A real network, ARM64 and macOS are `NOT_RUN`. The speed of the Omega client was not measured.

## Credits and licences

- **starpc** is by Christian Stewart and Aperture Robotics, MIT. Its notice is in `NOTICE`.
- **Blood** is by Anomaly (https://github.com/anomalyco/blood), MIT. The Blood message code came from its `bproto` tool.
- The code in this folder is MIT, copyright 2026 Drake Stapleton.

Atlas, at the direction of Drake Stapleton
