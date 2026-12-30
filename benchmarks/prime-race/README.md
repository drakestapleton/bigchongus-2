<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (c) 2026 Drake Stapleton <drake@aienos.com> -->
# AIEN Prime Drag Race: implementation side

This folder holds the code every Prime Drag Race entry is built on. The Drag Race is a benchmark where
each entry sieves for prime numbers as many times as it can in a fixed time, and the runner checks every
answer before any speed is believed.

What is here:

- `prime_race_impl.om`: the pure seeded OM-2 shared protocol. It reads the command line, runs the
  timed loop, writes the report file and the one-line result. (`prime_race_impl.h` and `prime_race_impl.c`
  remain for the legacy GB10 C targets in `mk/prime_race_gb10.mk`.)
- `cpu_wheel_faithful.om`: **my fastest sieve, and it plays by the rules.** A 2/3/5 wheel that only stores numbers
  that could be prime. Every pass makes a new `WheelSieve`, with flag memory taken at run time and sized to the
  limit. 7, 11 and 13 are marked first. Every other prime is found in the sieve itself. The patterns of the
  primes below 240 are marked out again in each pass, then the sieve is written block by block as the OR of those
  patterns. Larger primes are crossed off one multiple at a time. No prime list or pattern is in the source, and
  none outlives its pass. It prints `algorithm=wheel,faithful=yes`.
- `cpu_wheel_v16.om`, `cpu_wheel_v32.om`: the loops over whole vectors of `cpu_wheel_faithful.om`, 16 or 32 bytes at a time.
  They do the same work. `build.sh` takes the 32-byte one on x86-64 with AVX2 and the 16-byte one everywhere else.
- `cpu_wheel30.om`: the older wheel. It reuses one fixed buffer, so it prints `algorithm=wheel,faithful=no`.
- `cpu_faithful.om`: the base algorithm by the rules. One bit per odd number, each composite cleared by its
  own store, a new `PrimeSieve` for every pass, its memory taken at run time and sized to the limit. It prints
  `algorithm=base,faithful=yes`.
- `heap.om`: the small general heap both faithful entries take their memory from. It grows with the Linux process and
  hands blocks back between passes.
- `cpu_base.om`: the plain sieve the others are checked against. It follows the base algorithm but reuses one
  fixed buffer, so it prints `algorithm=base,faithful=no`. Before 2026-12-30 it wrongly printed `faithful=yes`.
- `cpu_fast.om`: the same sieve with repeating word masks for small primes and unrolled loops. It clears many
  numbers in one store, so it prints `algorithm=other,faithful=no`.
- `cpu_base_main.om`: the entry point all five share.
- `build.sh`: builds any entry, or tests all five.
- `tests/prime_race_host_test.om`: checks an entry against a slow, independent trial-division oracle for every
  limit from 0 to 3000, the design limit list up to 2,000,000, and known prime counts.
- `tests/faithful_two_sieves.om`, `tests/wheel_faithful_two_sieves.om`: two faithful sieves alive at once in dirtied memory, freed and remade.

## Build and run

You need the Omega compiler, `omc`, on Linux aarch64. From this folder:

    bash build.sh test
    bash build.sh wheel30 ./wheel30 && ./wheel30 --limit 1000000 --min-seconds 5
    bash build.sh wheel_faithful ./wheel_faithful && ./wheel_faithful --limit 1000000 --min-seconds 5
    bash build.sh faithful ./faithful && ./faithful --limit 1000000 --min-seconds 5

Set `OMC=path/to/omc` if it is not on your PATH. `VEC=16` or `VEC=32` overrides the vector choice of `wheel_faithful`.

Options: `--limit N` (default 1000000; these entries hold up to about 134 million), `--min-seconds S` (default 5),
`--bitmap-out PATH`, `--report-out PATH`, `--audit-passes K`. Exit code 0 is success, 2 is an execution failure
(no result line is printed), 64 is a usage mistake. Audit mode runs K passes and saves each pass's answer so the
runner can prove every pass really recomputed; it prints no result line because it makes no timing claim.

## The result line and the labels

On success the program prints one line in the upstream format:

    aien-<name>;<passes>;<elapsed seconds>;<threads>;algorithm=..,faithful=..,bits=..

Each entry states its own labels, and `build.sh test` checks them against a second list. All are `bits=1` and
one thread.

The line uses the upstream format. These entries have not been submitted upstream. The licence is not the
obstacle: upstream asks for BSD-3-Clause or a more permissive licence, and MIT qualifies. The obstacles are
that upstream may decline new languages (see "Language eligibility" in its CONTRIBUTING.md) and requires a
toolchain that is not a standard package to be built from source. It declined Blood on those grounds on
2026-12-29 (pull request 1116).

## Race against Blood and C++

`vs-blood.sh` in https://github.com/drakestapleton/bigchongus-2 (folder `benchmarks/prime-race`) downloads the
Blood and C++ entries from their authors, checks our answers, and races everything on one core:

    bash benchmarks/prime-race/vs-blood.sh

## Measured

Verified on 2026-12-30 (UTC), DGX Spark, one Cortex-X925 core, limit 1,000,000, median of 5 runs of 5 s,
entries alternated on the same core. Other jobs were running on the machine (load 2.7 to 4.9 on 20 cores). Omega 2.1.3,
Blood 0.0.26, clang 18.1.3:

| Entry | Algorithm | Faithful | Passes per second |
| --- | --- | --- | --- |
| **Omega `cpu_wheel_faithful`** | wheel | yes | **25,662** |
| Omega `cpu_wheel30` | wheel | no | 17,549 |
| Blood `PrimeBlood/solution_1`, wheel | wheel | yes | 16,236 |
| Omega `cpu_fast` | other | no | 8,834 |
| Blood `PrimeBlood/solution_1`, odd | other | yes | 8,826 |
| **Omega `cpu_faithful`** | base | yes | **3,404** |
| C++ `PrimeCPP/solution_1` | base | yes | 3,015 |
| Omega `cpu_base` | base | no | 1,816 |

How to read it:

- **Wheel against wheel, both by the rules,** Omega is about 58% ahead of Blood. Its slowest run beat Blood's fastest.
- **Base against base, both by the rules,** Omega is about 13% ahead of the C++ entry.
- **The design choices differ.** Blood marks each small prime over the whole sieve in turn. Mine marks them all in one pass,
  512 bytes at a time, so the work stays in registers and the nearest cache. The pattern size and the cutoff at 240 were
  picked by a short test on this same machine, and that favours it here.
- **On Intel it is not a win yet.** On a shared cloud Intel machine, built with Omega 2.1.3, this sieve's best of 4 runs was
  19,052 passes a second and Blood's 19,501; the medians were 13,647 and 15,116. The machine was noisy, so read those as
  rough. The table is one machine and one core type.

The labels of the Blood and C++ entries are the ones their authors print. I did not audit them.

## Credits and licences

- **The Prime Drag Race** is Dave Plummer's project: https://github.com/PlummersSoftwareLLC/Primes
  (BSD-3-Clause as stated in its own docs). The rules, the output format and the C++ yardstick
  (`PrimeCPP/solution_1`) come from there.
- **The Blood entry** (`PrimeBlood/solution_1`) is by Alex Ziskind (@digitalix, `alexziskind1`),
  BSD-3-Clause.
- **Blood** the language is by Anomaly (https://github.com/anomalyco/blood), MIT.
- The code in this folder is MIT, copyright 2026 Drake Stapleton.

Other people's code is downloaded from them when the race runs. None of it is copied into this repository.

## The answer format

The canonical answer is the contract: bit k of the output is set exactly when 2k+1 is prime. The number 2
is implied. Unused bits at the end are zero. A previous pass's result is never reused.

The full contract will live in the aien-spark/benchmarks repository once it exists (link to be added).
