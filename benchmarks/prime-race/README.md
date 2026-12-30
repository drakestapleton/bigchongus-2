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
- `cpu_wheel30.om`: **our fastest sieve.** A 2/3/5 wheel that only stores numbers that could be prime. It
  reuses one fixed buffer, so it prints `algorithm=wheel,faithful=no`.
- `cpu_faithful.om`: **the one that plays by the rules.** One bit per odd number, each composite cleared by its
  own store, a new `PrimeSieve` for every pass, its memory taken at run time and sized to the limit. It prints
  `algorithm=base,faithful=yes`. The memory comes from a small general heap in the same file, which grows with
  the Linux process and hands blocks back between passes.
- `cpu_base.om`: the plain sieve the others are checked against. It follows the base algorithm but reuses one
  fixed buffer, so it prints `algorithm=base,faithful=no`. Before 2026-12-30 it wrongly printed `faithful=yes`.
- `cpu_fast.om`: the same sieve with repeating word masks for small primes and unrolled loops. It clears many
  numbers in one store, so it prints `algorithm=other,faithful=no`.
- `cpu_base_main.om`: the entry point all four share.
- `build.sh`: builds any entry, or tests all four.
- `tests/prime_race_host_test.om`: checks an entry against a slow, independent trial-division oracle for every
  limit from 0 to 3000, the design limit list up to 2,000,000, and known prime counts.
- `tests/faithful_two_sieves.om`: two faithful sieves alive at once in dirtied memory, freed and remade.

## Build and run

You need the Omega compiler, `omc`, on Linux aarch64. From this folder:

    bash build.sh test
    bash build.sh wheel30 ./wheel30 && ./wheel30 --limit 1000000 --min-seconds 5
    bash build.sh faithful ./faithful && ./faithful --limit 1000000 --min-seconds 5

Set `OMC=path/to/omc` if it is not on your PATH.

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
entries alternated on the same core while other jobs were running. Omega 2.1.3, Blood 0.0.26, clang 18.1.3:

| Entry | Algorithm | Faithful | Passes per second |
| --- | --- | --- | --- |
| **Omega `cpu_wheel30`** (our fastest) | wheel | no | **17,553** |
| Blood `PrimeBlood/solution_1`, wheel | wheel | yes | 16,156 |
| Omega `cpu_fast` | other | no | 8,838 |
| Blood `PrimeBlood/solution_1`, odd | other | yes | 8,807 |
| **Omega `cpu_faithful`** (by the rules) | base | yes | **3,402** |
| C++ `PrimeCPP/solution_1` | base | yes | 3,022 |
| Omega `cpu_base` | base | no | 1,816 |

How to read it:

- **By the rules, base against base,** Omega is about 13% ahead of the C++ entry.
- **Our fastest sieve** is about 9% ahead of Blood's wheel, but it is not a like for like win: Blood builds a new
  sieve every pass and ours reuses a buffer.
- **Under the faithful rules Blood is ahead.** Both of its entries are faster than any faithful sieve we have.

The labels of the Blood and C++ entries are the ones their authors print. We did not audit them.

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
