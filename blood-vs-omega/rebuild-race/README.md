# Omega 2.1.3 vs Blood 0.0.26: rebuild race

One command, Linux aarch64 or x86-64. It downloads both compilers, checks their SHA-256, and builds the same 250,000-line file.

```bash
bash blood-vs-omega/rebuild-race/race.sh
```

Measured 2026-12-29 (UTC) on a DGX Spark (20 cores, aarch64), medians of 15 runs, with other work running on the machine. Raw data: `results-spark-gb10/`.

| Test | Omega | Blood dev | Blood release |
| --- | --- | --- | --- |
| Clean build | 40.01 ms | 2768.77 ms | 4438.52 ms |
| One-line edit | 41.01 ms | 1664.34 ms | 1770.35 ms |
| No change | 41 ms (rebuilds everything) | 26.51 ms | 34.56 ms |
| Peak memory, clean build | 3 MiB | 963 MiB | not measured |

**Blood wins when nothing has changed**, because it skips the work and Omega does not. This measures build time only, not the speed of the built program. x86-64 numbers: NOT_RUN.
