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
- `cpu_base.om` and `cpu_base_main.om`: the plain, conventional CPU sieve in pure seeded OM-2 (one thread,
  one bit per odd number, built the way the upstream "base" rules describe). It is the yardstick the faster
  entries are compared to.
- `cpu_fast.om`: the same sieve with a faster crossing-off step: repeating word masks for primes under 64
  and 8x unrolled loops above that. It clears many numbers in one store, so it does **not** fit the
  upstream "base" rule (clear every composite individually) and prints `algorithm=other,faithful=no`.
- `tests/prime_race_host_test.om`: pure seeded OM-2 host test checking `cpu_base` against a slow,
  independent trial-division oracle for every limit from 0 to 3000, the design limit list up to 2,000,000,
  and known prime counts.

## Build and run

From the repository root:

    make prime-race-cpu
    ./bench/prime_race/build/cpu_base --limit 1000000 --min-seconds 5

    make prime-race-host-test

Options: `--limit N` (default 1000000, at most 2^40), `--min-seconds S` (default 5), `--bitmap-out PATH`,
`--report-out PATH`, `--audit-passes K`. Exit code 0 is success, 2 is an execution failure (no result
line is printed), 64 is a usage mistake. Audit mode runs K passes and saves each pass's answer so the
runner can prove every pass really recomputed; it prints no result line because it makes no timing claim.

## The result line and the labels

On success the program prints one line in the upstream format:

    aien-<name>;<passes>;<elapsed seconds>;<threads>;algorithm=..,faithful=..,bits=..

The labels say honestly what the entry does. `cpu_base` is `algorithm=base`, `faithful=yes` (it builds a
fresh sieve each pass, like upstream), `bits=1`, one thread.

The line uses the upstream format. These entries have not been submitted upstream. The licence is not the
obstacle: upstream asks for BSD-3-Clause or a more permissive licence, and MIT qualifies. The obstacles are
that upstream may decline new languages (see "Language eligibility" in its CONTRIBUTING.md) and requires a
toolchain that is not a standard package to be built from source. It declined Blood on those grounds on
2026-12-29 (pull request 1116).

## Race against Blood and C++

    bash benchmarks/prime-race/vs-blood.sh

## Measured

Verified on 2026-12-29 (UTC), DGX Spark, one Cortex-X925 core, limit 1,000,000, median of 5 runs of 5 s,
entries alternated on the same core while other jobs were running:

| Entry | Class | Passes per second |
| --- | --- | --- |
| Omega `cpu_fast` | other, not faithful | 8,836 |
| C++ `PrimeCPP/solution_1` | base, faithful | 3,018 |
| Omega `cpu_base` | base, faithful | 1,816 |

`cpu_fast` is not the same class as the C++ entry. Within the base rules, C++ was still ahead of Omega.

## Credits and licences

- **The Prime Drag Race** is Dave Plummer's project: https://github.com/PlummersSoftwareLLC/Primes
  (BSD-3-Clause as stated in its own docs). The rules, the output format and the C++ yardstick
  (`PrimeCPP/solution_1`) come from there.
- **The Blood entry** (`PrimeBlood/solution_1`) is by Alex Ziskind (@digitalix, `alexziskind1`),
  BSD-3-Clause.
- **Blood** the language is by Anomaly (https://github.com/anomalyco/blood), MIT.
- The code in this folder is MIT, copyright 2026 Drake Stapleton, written with help from Claude.

Other people's code is downloaded from them when the race runs. None of it is copied into this repository.

## The answer format

The canonical answer is the contract: bit k of the output is set exactly when 2k+1 is prime. The number 2
is implied. Unused bits at the end are zero. A previous pass's result is never reused.

The full contract will live in the aien-spark/benchmarks repository once it exists (link to be added).
