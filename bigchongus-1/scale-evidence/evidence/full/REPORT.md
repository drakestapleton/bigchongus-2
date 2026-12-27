# One billion lines in one source file

Each compiler received the same read-only main.blood on Linux ARM64.
The serial trials used the same 80 GiB virtual address limit. GNU time
records elapsed time until failure and peak resident memory. No build
produced an executable. Generation and verification were timed separately.
The fourth run is a diagnostic with 100 GiB of virtual address space and
failed memory mappings traced. It is excluded from the comparison.

## Input verification

The first line below gives the counted lines and bytes, followed by the
SHA-256 before and after all trials. The inode and timestamps were checked
after each individual attempt. All checks matched.

```
 1000000000 57440915185
e1c7fc33171d1507d052ec870d6ed48657d050b323b6a6526e39f7ade4313d7d  work/main.blood
e1c7fc33171d1507d052ec870d6ed48657d050b323b6a6526e39f7ade4313d7d  work/main.blood
Linux 7.0.0-1019-nvidia aarch64 GNU/Linux
rustc 1.98.1 (48a229cea 2026-09-01)
blood 0.0.23 (#b1d2108a, store vintage #ce5d0f30)
release_version	2.0.4
TrillionLines revision
f4f72246a9f41375ec9f755ffcccf1b9b46d973c
UTC run start and finish
2026-12-26T23:50:19Z
2026-12-26T23:55:20Z
```

## omc

```
nice -n 19 ionice -c3 prlimit --as=85899345920 -- omc --mode rust --out omc-program
stdin=main.blood
	Elapsed (wall clock) time (h:mm:ss or m:ss): 0:29.24
	Maximum resident set size (kbytes): 56093636
	Exit status: 61
omc: uncol I/O error
pos:	57440915185
```

## rustc

```
nice -n 19 ionice -c3 prlimit --as=85899345920 -- rustc --crate-type lib --emit=obj -C panic=abort -C overflow-checks=no -C symbol-mangling-version=v0 main.blood -o bench.o
	Elapsed (wall clock) time (h:mm:ss or m:ss): 0:31.63
	Maximum resident set size (kbytes): 56130700
	Exit status: 1
error: couldn't read `main.blood`: text files larger than 4294967294 bytes are unsupported
```

## blood

```
nice -n 19 ionice -c3 prlimit --as=85899345920 -- blood build main -o blood-program
	Elapsed (wall clock) time (h:mm:ss or m:ss): 0:32.48
	Maximum resident set size (kbytes): 33620536
	Exit status: 101
blood trap: arena_out_of_memory in std.bytes.Bytes.grow (expr 9)
```

## blood-diagnostic

```
nice -n 19 ionice -c3 prlimit --as=107374182400 -- blood build main -o blood-program
	Elapsed (wall clock) time (h:mm:ss or m:ss): 0:50.03
	Maximum resident set size (kbytes): 67165004
	Exit status: 101
blood trap: arena_out_of_memory in std.bytes.to_str (expr 4)
1769930 mmap(NULL, 68719480832, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0) = -1 ENOMEM (Cannot allocate memory)
1769930 mmap(NULL, 68719611904, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0) = -1 ENOMEM (Cannot allocate memory)
1769930 +++ exited with 101 +++
```

## How far each got

Omega consumed stdin to EOF. Its Rust front end requests one extra byte
and checks a fixed source buffer limit before lowering. A separate test
padded the valid 1,000-line control with spaces. One additional space
turned a working program into the same I/O diagnostic. See
[the two inputs by hash](omc/boundary.log) and [the source check](omc/source-check.txt).

Rust reported an unsupported text file size. Blood failed while growing
its read buffer, then reached conversion to text in the larger diagnostic.
The trace shows the operating system rejected a second large allocation.
These observations do not establish a maximum Blood input size. Sampled
process read counters include reads of other files. They do not count
lines parsed or compiled. No compiler produced a runnable billion-line result.

## Replay

Allow space for the full input and compiler output. Use an isolated
directory on a machine with sufficient headroom. Generate the source
once and use each saved command in that directory with package.blood.
For Omega redirect stdin from main.blood. No other trial needs redirection.
The 1,000-line positive controls all ran successfully. See control.log.

```sh
omc --out stream < stream.om
./stream 1000000000 > main.blood
wc -lc main.blood
sha256sum main.blood
```

See tools.sha256 for tool hashes. Samples are approximate snapshots.
Times are from single low-priority attempts on a shared machine.
