# Cloud x86-64 run · 27 December 2026 UTC

[Combined summary](summary.tsv) · [Kit hashes](kit.sha256) · [Billion-line log](billion.log)

One timed comparison per rung at commit `ecf73ab4ed2a3675c8d913416981b37c8e08abd1`, on Linux x86-64, Intel Xeon Platinum 8573C, 32 GiB memory limit, four CPU equivalents. The host reported five visible CPUs. Rust 1.98.1 used the default LLVM backend and `-C opt-level=0`. Omega 2.1 RC used the specialized scalar Rust streaming mode. Earlier Rust-only smoke tests warmed the 10k case. Treat these as individual observations on this workload.

| Raw receipts | rustc build | Omega build | rustc peak KiB | Omega peak KiB | rustc / Omega execution ms |
|---|---:|---:|---:|---:|---:|
| [10k](10k/) | 1.674 s | 0.006 s | 208008 | 1068 | 9 / 4 |
| [100k](100k/) | 14.398 s | 0.032 s | 1376868 | 2604 | 14 / 5 |
| [1m](1m/) | 153.870 s | 0.206 s | 11372580 | 9004 | 137 / 10 |
| [1b](1b/) | NOT_RUN | 335.645 s | — | 1662252 | — / 9608 |

Wall times come from the runner and include process launch. GNU time logs report peak compiler RSS. The 1b clock includes live Zstandard decompression of the cached archive and excludes generation, hashing, audit and controls. The runner omits rustc at 1b by design.

## Review without running binaries

From the checkout root with Python 3, run

```sh
python3 receipts/cloud-x86linux-20261227/verify.py
```

This checks [receipt checksums](SHA256SUMS), summary rows, source pins, compiler RSS, timing exit codes, controls and the earlier [x86-64 reference](../cloud-x86linux-1b/). It checks consistency of recorded evidence. The large inputs and executables are excluded, so independently measuring times or hashing fresh outputs requires a rerun.

- All original programs returned 0. Altered tails returned 1. The [1m summary](1m/summary.tsv) records the runner's 120 s cutoff as `SKIPPED_SLOW`. A separate [successful compile](1m/negative-rustc/compile.time) and [program exit 1](1m/negative-rustc/status) complete that check.
- The [1b ELF digest](1b/program.sha256), [audit](1b/audit) and [three changed bytes](1b/diffs) match the earlier run. The [1b summary](1b/summary.tsv) records the 1m coefficient probe exit 1, syntax rejection exit 61 at [line 1000001](1b/invalid.err) and preservation of the original ELF. These probe outcomes come from runner assertions.
- The [kit](kit.sha256) matched the repository archive pin and the uploaded copy byte for byte. The 10k input was initially generated with a local translation of `source/stream.om` and compared byte for byte with the native generator. The other inputs came from that generator. Both hashes for 1b passed. The compressed file contained 11,801,506,777 bytes as in `expected/1b-compressed.bytes`, eight fewer than the JSON manifest reports.

## Reproduce

Use the [repository prerequisites](../../README.md#reproduce-locally-linux-x86-64--arm64-or-macos-arm64) on x86-64 Linux with Rust 1.98.1, GNU time, GNU coreutils, zstd and at least 35 GB free. From the repository root, run each command separately and inspect each summary before advancing. The first run downloads the pinned native kit from Hugging Face. The last run generates and compresses a 57.44 GB stream and builds two approximately 7.8 GB executables.

```bash
export LC_ALL=C TZ=UTC
timeout -k 10s 120s bash scripts/bench.sh --source gen --rustc-timeout 60 10k
timeout -k 10s 300s bash scripts/bench.sh --source gen --rustc-timeout 180 100k
timeout -k 10s 1500s bash scripts/bench.sh --source gen --rustc-timeout 600 1m
timeout -k 10s 7200s bash scripts/bench.sh --source gen 1b
VERIFY_DECOMPRESSED=1 bash scripts/verify_dataset.sh data
sha256sum -c receipts/cloud-x86linux-20261227/kit.sha256
```

The recorded run used isolated data, tools and result paths. Its runner copy changed the GNU time path and added checks for successful Rust negative compilation and a zero original 1b exit. It pre-generated the compressed input before starting the 1b timeout. Check the negative compile logs and original exit explicitly with the stock runner. Build paths can affect Rust binary hashes.

To repeat the supplemental Rust control from the checkout root after generating 1m, run in Bash with GNU time at its standard path.

```bash
(
  set -eo pipefail
  d=$(mktemp -d)
  cp driver.rs "$d/"
  { head -c -128 data/1m.rs; cat expected/1m-negative.txt; } > "$d/workload.rs"
  sha256sum -c expected/1m-bad.sha256 < "$d/workload.rs"
  timeout -k 10s 600 /usr/bin/time -v -o "$d/compile.time" rustc -C opt-level=0 "$d/driver.rs" -o "$d/program"
  sha256sum -c expected/1m-bad.sha256 < "$d/workload.rs"
  rc=0
  timeout 30 "$d/program" || rc=$?
  echo "$rc" | tee "$d/status"
  test "$rc" -eq 1
)
```
