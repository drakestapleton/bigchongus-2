<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (c) 2026 Drake Stapleton <drake@aienos.com> -->
# AGENTS.md: Running and Verifying BigChongus 2 Benchmarks

BigChongus 2 is a universal compiler and systems benchmark repository comparing Pure Seeded Omega 2.1 (`omc`) against Rust (`rustc` LLVM and Cranelift), Blood, C/C++ (GCC and Clang), Go, Swift, Forge, Rattle, and GNU coreutils on identical inputs with bit-exact verification and negative controls.

This file gives coding agents exact, tested commands to build, run, verify, record, and report every benchmark in this repository without guessing flags or paths.

## 1. Prerequisites and Compiler Discovery

Most suites run on Linux (`aarch64` or `x86_64`) and Apple Silicon macOS (`arm64`) with CPU only (no GPU required).

- **Omega compiler (`omc`):**
  - **Zero-binary cold bootstrap (default on Linux `aarch64` and `x86_64`):** Run `sh seed/omega-from-seed.sh` to build `seed/out/omc` directly from the 408-byte AArch64 hex seed (`seed/rung0/seed0.hex`) or 328-byte x86-64 hex seed (`seed/x86_64/seed0_x86_64.hex`) with zero prebuilt binaries and zero downloads. `scripts/bench.sh` auto-runs this bootstrap if no `omc` binary is present.
  - Most scripts auto-resolve `omc` in order: explicit `--omc` / `OMC=...`, `seed/out/omc*`, `tools/BigChongus-2.1/<target>/omc`, `../omega-mv/seed/out/omc*`, `command -v omc`, or `$HOME/.local/bin/omc`.
  - Optional prebuilt kits are still mirrored at https://huggingface.co/datasets/drakestapleton/bigchongus-billion-lines (`--source hf`).
- **Competitor toolchains (install what you want to compare):**
  - `rustc` (stable + optional `nightly` with `rustc-codegen-cranelift-preview`) and `mold` linker (`/usr/bin/mold`).
  - `gcc`, `g++`, `go`, `python3`, `zstd`, `curl`, `sha256sum` (or `shasum`); GNU or BSD `/usr/bin/time` is optional (missing `time` falls back to portable shell timing with `NOT_MEASURED` RSS).
  - Optional: `blood` (`0.0.23+`), `clang++`, `swift`, `evidentia_kernel_v2`, `omega-inspector`.
- **Optional sibling checkout (`omega-mv`):**
  - Core cross-language suites (Rust 10K-1B, Blood 250K, Crucible v1/v2, Slow-Sort, Maze BFS, OMC Perf, Prime Drag Race, Hutter, paired OMC Efficiency) run standalone inside this repo.
  - A few full-harness scripts in the research suites (`omc-efficiency/rm3/run_rm3.sh`, `inference-cost/driver.sh`, `math-discovery/verify.sh`, `q36-conformance/check.mk`, `energy-h2h/verify.sh`) import shared units (`seed/ng/`, `seed/json/`, `seed/net/`, `om/tls/`) from a sibling `omega-mv` checkout. Both standalone and full `omega-mv` commands are documented below.

---

## 2. How to Run Each Benchmark

Run all commands from the repository root unless noted otherwise. Put temporary build outputs under a fresh temp directory (`mktemp -d`) and clean them up afterward.

### 2.1 Same-Bytes Rust (`10k`, `100k`, `1m`, `1b`)

Compiles byte-identical `workload.rs` files with `rustc` (via 3-line [driver.rs](driver.rs)) and Omega 2.1 (`omc --mode rust --stream`), verifying input SHA-256 before and after both builds, compile wall time, compile peak RSS, binary size, execution wall time, runtime peak RSS, exit `0`, and changed-answer negative control exit `1`.

```bash
# Cold-bootstrap omc from 408 B (ARM64) or 328 B (x86-64) hex seed with zero prebuilt binaries
sh seed/omega-from-seed.sh

# Run the 10k benchmark 100% offline using committed workloads/10k.rs (auto-bootstraps omc if missing)
./scripts/bench.sh 10k

# Run the 10k / 100k / 1m ladder offline (generates 100k/1m locally from source/stream.om)
./scripts/bench.sh ladder

# Challenge both compilers on an unseen auditor-seeded workload (source/gen_independent.om)
./scripts/bench.sh --independent --seed 987654 --lines 25000

# Run the 1-billion-line Omega 2.1 benchmark (pass --source hf to download 11.80 GB data/1b.rs.zst; needs >= 35 GB free disk)
# Note: 1b (57.44 GB) is NOT_RUN for rustc due to rustc's 4 GiB SourceMap BytePos(u32) limit.
./scripts/bench.sh 1b --source hf --skip-rustc

# Verify generated or downloaded dataset files against frozen SHA-256 manifests
./scripts/verify_dataset.sh data/
```

For fair five-way `rustc` comparisons on `10k`/`100k`/`1m`, test all four real Rust configurations alongside Omega 2.1 and record both compile RSS and runtime RSS with `/usr/bin/time -v`:
1. Default LLVM `-O0`: `rustc -C opt-level=0 driver.rs -o app`
2. Tuned LLVM `-O0` + `mold`: `rustc -C opt-level=0 -C debuginfo=0 -C overflow-checks=no -C panic=abort -C codegen-units=256 -C link-arg=-fuse-ld=mold driver.rs -o app`
3. LLVM `-O3` + `mold`: `rustc -C opt-level=3 -C debuginfo=0 -C overflow-checks=no -C panic=abort -C codegen-units=256 -C link-arg=-fuse-ld=mold driver.rs -o app`
4. Nightly Cranelift + `mold`: `rustc +nightly -Z codegen-backend=cranelift -C opt-level=0 -C debuginfo=0 -C overflow-checks=no -C panic=abort -C codegen-units=256 -C link-arg=-fuse-ld=mold driver.rs -o app`

- **Colab x86-64 notebook:** [notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb](notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb)

### 2.2 Blood vs. Omega (250,000-Line Compile Race & Apple M2 Staged)

Compiles the frozen 250,000-line `blood-vs-omega/250k-compile-race/main.blood` (`14,375,089` bytes) with `blood` (if installed) and Omega 2.1, verifies `stream.om` regenerates `main.blood` bit-for-bit, runs reversed pairs, and verifies the changed-answer negative control (`25065 -> 25066`) exits `1`.

```bash
# Run Omega + generator + negative control (auto-runs blood side-by-side if blood is on PATH)
bash blood-vs-omega/250k-compile-race/repro.sh

# Pin explicit compiler paths or CPU affinity
OMC=/path/to/omc BLOOD=/path/to/blood TASKSET="taskset -c 16-19" \
  bash blood-vs-omega/250k-compile-race/repro.sh
```

- **Apple M2 full-compiler swap (`blood-vs-omega/omega-blood-m2/` & `receipts/macos-m2-omega-blood/`):** Verified physical Apple M2 results (`330 KB` vs `667 KB`, `68.1 ms` vs `2,701.9 ms` cold compile, `4.79 ms` vs `9.49 ms` shared-prefix attention, `288` vs `235 tok/s` 16-agent decode, `9/9` parity, honest short-prompt warm TTFT `479.4` vs `380.9 ms`), 38s 1080p60 video (`videos/omega-blood-m2-vs-bloodcpp.mp4`), and 8 photographs (`photos/`). Run the strictly POSIX `/bin/sh` reproducer (works in macOS default `zsh` or `/bin/sh`, auto-uses local/bootstrapped `omc` or fetches SHA-256-verified `tools/omega-2.1-blood/{a64macos/omc-macos,a64linux/omc}` from Hugging Face):

```sh
# Compile unmodified Heman10x-NGU/blood.cpp (b725c792), verify 22/22 SHA-256, 330,432 B Mach-O,
# otool -L, nm -u = 0, and Metal selfcheck (also verifies cross-compile on Linux aarch64)
./blood-vs-omega/omega-blood-m2/repro.sh

# Optional: also run Llama-3.2-3B Q4_0 greedy + 8/16-agent Metal benchmark & blood_cpp parity check
./blood-vs-omega/omega-blood-m2/repro.sh --bench --model /path/to/l32-3b-q4_0.gguf
```

See `receipts/macos-m2-omega-blood/run.txt` for the full raw Apple M2 rounds and alternation commands.

### 2.3 BigChongus 1 Archive (`bigchongus-1/`)

Read-only historical receipts and raw TSVs from BigChongus 1 (`bigchongus-1/gauntlet/` and `bigchongus-1/scale-evidence/`). Do not modify or overwrite existing receipts. Inspect with:

```bash
cat bigchongus-1/gauntlet/RUN.txt
cat bigchongus-1/gauntlet/WORDS.txt
cat bigchongus-1/gauntlet/controls.log
```

### 2.4 AIEN Crucible v1.0, v2.0, and v3.0 Spec (`crucible/`)

Every contender must emit the exact same 256-bit SHA-256 digest and pass adversarial input & mutant gates.

```bash
# 1. Verify Crucible v1 golden vectors (4096, 65536, 262144) and 7/7 single-bug mutants
sh crucible/gate_crucible.sh

# 2. Benchmark installed compilers on Crucible v1 (64 MiB = 262144 frames)
# IMPORTANT: Use contender ID "rust_llvm" (NOT "rust"). Other IDs include omega, cpp_gcc, cpp_clang, go, swift, python.
sh crucible/run.sh --size 262144 --rounds 3 --only omega,rust_llvm,cpp_gcc,go

# 3. Benchmark Crucible v2 (14 modules: crypto, SQL, UTF-8, parser, FFT, VM)
sh crucible/run_v2.sh --profile quick --mode pure --only omega --rounds 1 --warmup 0
sh crucible/run_v2.sh --profile standard --mode pure --only omega,rust_llvm,cpp_gcc --rounds 3
```

- **Honest scope notes:**
  - On Linux `aarch64`, Crucible v2 `omega` currently reports `13/14 PARTIAL` (`M07:MISSING_PRIMITIVE(atomics)`); Apple M2 `Darwin_arm64` passes `14/14 EXACT`. Always report `PARTIAL` honestly.
  - Crucible v3.0 ([crucible/SPEC_V3.md](crucible/SPEC_V3.md)) is **`SPEC_ONLY` / `NOT_RUN`**.

### 2.5 Slow-Sort (`benchmarks/slow-sort/`)

Tests pure-Omega 257-way MSD radix + LCP + merge sort (`omega_sort.om`) against GNU `sort`, GCC `libstdc++`, Clang `libc++`, and Rust `sort_unstable` across all four 100 MB adversarial datasets from `tczajka/slow-sort`.

```bash
# Build omega_sort standalone
sh benchmarks/slow-sort/build.sh --out /tmp/slow-sort-bench/omega_sort

# Run full suite: prep (fetch upstream generate.py/sort.cpp/sort.rs) + 10/10 unit tests + 3/3 mutants + 4x 100 MB bench
sh benchmarks/slow-sort/run_bench.sh --phase all --work /tmp/slow-sort-bench --timeout 60

# Run individual phases
sh benchmarks/slow-sort/run_bench.sh --phase unit --work /tmp/slow-sort-bench
sh benchmarks/slow-sort/run_bench.sh --phase mutate --work /tmp/slow-sort-bench
```

- **Expected pass criteria:** `10/10` unit tests PASS, `3/3` mutants CAUGHT, and all 4x 100 MB datasets match `LC_ALL=C sort --parallel=1` SHA-256 bit-for-bit (`random.txt`, `slow-libstdc++-16.txt`, `slow-libc++-23.txt`, `slow-rust-1.100.txt`).

### 2.6 Maze BFS Race (`benchmarks/maze-race/`)

Runs 250,000 fresh BFS solves on an 11x9 (99-cell, 30-move) maze (`race.txt`), keeping 100% runtime bounds checks active on Omega (`trap 3 BOUNDS`, exit `103`) and Rust (`#![forbid(unsafe_code)]`).

```bash
# Build omega_maze standalone and Track B Rust control
sh benchmarks/maze-race/build.sh --out /tmp/maze-race-bench/omega_maze
rustc -O -o /tmp/maze-race-bench/rust_flat benchmarks/maze-race/flat_control.rs

# Run single timed check (250,000 solves; total must equal 7750000 and traces must match byte-for-byte)
taskset -c 5 /tmp/maze-race-bench/omega_maze < benchmarks/maze-race/race.txt > /tmp/maze-race-bench/om.out
taskset -c 6 /tmp/maze-race-bench/rust_flat  < benchmarks/maze-race/race.txt > /tmp/maze-race-bench/rs.out
diff -u <(sed '$d' /tmp/maze-race-bench/om.out) <(sed '$d' /tmp/maze-race-bench/rs.out)

# Negative control: out-of-bounds neighbor 200 MUST exit 103 (trap 3 BOUNDS)
printf '4 0 3 1\n1 200\n0\n0\n0\n' | /tmp/maze-race-bench/omega_maze; echo "exit=$?"

# Full harness (unit 6/6 + mutate 4/4 + 12-round interleaved race; pass --omc if needed)
sh benchmarks/maze-race/run_bench.sh --phase all --work /tmp/maze-race-bench --omc "$(command -v omc)"
```

- **Hardware note:** Rattle only ships for `x86_64` Linux with AVX2; mark it `BLOCKED_HARDWARE` on ARM64 hosts.

### 2.7 OMC Perf: 22 Pure-Omega Workloads (`benchmarks/omc-perf/`)

Compiles and runs 7 Fire + 15 Forge compute workloads (`matmul_neon`, `mandelbrot`, `nbody`, `sieve`, `sort`, `spectral_norm`, `threaded_interp`, etc.) with exact stdout parity against `.expect` files.

```bash
# Run all 22 workloads (3 rounds default, or --rounds 1 for quick check)
sh benchmarks/omc-perf/run.sh --rounds 3

# Filter by suite or pattern
sh benchmarks/omc-perf/run.sh --suite fire --rounds 1
sh benchmarks/omc-perf/run.sh --suite forge --filter matmul --rounds 3
```

- **Expected pass criteria:** `BENCH_HARNESS PASS (all workloads bit-exact)` across all 22/22 workloads.

### 2.8 OMC Efficiency + RM3 (`benchmarks/omc-efficiency/`)

Compares paired `.om` vs `.c` kernels (`arith`, `branch`, `fib`, `isort`, `leafcall`, `matmul`, `sieve`) for compile speed, binary size, execution time, and exact output parity.

```bash
# Standalone paired parity & timing check (7 kernels, Omega vs GCC -O3)
TMP=$(mktemp -d)
for k in arith branch fib isort leafcall matmul sieve; do
  omc < "benchmarks/omc-efficiency/kernels/$k.om" > "$TMP/${k}_om" && chmod +x "$TMP/${k}_om"
  gcc -O3 -o "$TMP/${k}_c" "benchmarks/omc-efficiency/kernels/$k.c"
  diff -u <("$TMP/${k}_om" 2>/dev/null) <("$TMP/${k}_c" 2>/dev/null) && echo "PASS $k"
done
rm -rf "$TMP"

# Full 11-kernel 4-arm interleaved RM3 benchmark (requires sibling omega-mv checkout with seed/ng/)
sh benchmarks/omc-efficiency/rm3/run_rm3.sh /path/to/omega-mv /tmp/om_rm3_run 2 7 5-9
```

### 2.9 Prime Drag Race (`benchmarks/prime-race/`)

Dave Plummer-style 5-second prime sieves (`limit = 1,000,000`), each checked by an independent 13,164-check pure-Omega trial-division oracle up to `2,000,000`. `wheel_faithful` is the fastest and plays by the upstream rules, and so does `faithful`. `wheel30` is labelled `faithful=no`.

```bash
TMP=$(mktemp -d)

# 1. Check answers, labels and memory of all five entries
bash benchmarks/prime-race/build.sh test

# 2. Build and run the 5-second pure-Omega sieves
for e in wheel_faithful faithful wheel30; do
  bash benchmarks/prime-race/build.sh $e "$TMP/$e"
  "$TMP/$e" --limit 1000000 --min-seconds 5 --bitmap-out "$TMP/$e.bits"
done

rm -rf "$TMP"
```

- **Expected pass criteria:** `build.sh test` prints `PRIME_RACE_HOST_TEST PASS` five times (`13164 checks, 0 failures` each) and `two live sieves in fresh memory: PASS` for both faithful entries. The runs print `aien-cpu-wheel-faithful;<passes>;<sec>;1;algorithm=wheel,faithful=yes,bits=1`, `aien-cpu-faithful;<passes>;<sec>;1;algorithm=base,faithful=yes,bits=1` and `aien-cpu-wheel30;<passes>;<sec>;1;algorithm=wheel,faithful=no,bits=1`. Each exported bitmap contains exactly `78,498` primes (`<= 1,000,000`, `2` implicit).

### 2.10 Hutter `enwik9` Lossless Compression (`benchmarks/hutter/`)

Single-binary pure-OM-2 rANS + context-mixing compressor (`hutter.om`): stdin-to-stdout with no args compresses; passing `d` decompresses.

```bash
TMP=$(mktemp -d)
omc < benchmarks/hutter/hutter.om > "$TMP/hutter" && chmod +x "$TMP/hutter"

# Compress and decompress any text corpus (or full 1 GB enwik9)
"$TMP/hutter" < README.md > "$TMP/out.omh"
"$TMP/hutter" d < "$TMP/out.omh" > "$TMP/restored.md"
cmp README.md "$TMP/restored.md" && echo "BIT-EXACT ROUNDTRIP PASS"

# Negative control: flip 1 byte in archive -> decoder must exit non-zero (CRC32 frame guard)
python3 -c 'p="'"$TMP"'/out.omh"; b=bytearray(open(p,"rb").read()); b[len(b)//2]^=0xFF; open(p+".bad","wb").write(b)'
"$TMP/hutter" d < "$TMP/out.omh.bad" >/dev/null 2>&1; echo "corrupt_exit=$? (expect non-zero)"
rm -rf "$TMP"
```

### 2.11 Pure-Omega Research Suites

#### Math Discovery (`benchmarks/math-discovery/`)
```bash
# Replay zero-axiom Evidentia OMEV02 counterexample proof (requires evidentia_kernel_v2)
evidentia_kernel_v2 --verify-v2 benchmarks/math-discovery/refutation.omev2 --no-axioms
evidentia_kernel_v2 --selftest

# Static strict scan of all 7 .om units (requires omega-inspector)
for f in intake eval_client score_deterministic mock_server refute_check pilot_runner health_probe; do
  omega-inspector scan --strict "benchmarks/math-discovery/$f.om"
done

# Full verification pipeline (requires sibling omega-mv for om/tls/sha2.om)
# Copy/run from omega-mv checkout or symlink om/tls/sha2.om, then: sh benchmarks/math-discovery/verify.sh
```

#### Inference Cost (`benchmarks/inference-cost/`)
```bash
# Standalone Pure-OM-2 scorer verification + negative control
TMP=$(mktemp -d)
(printf 'om2\n'; sed '/^om2$/d' benchmarks/inference-cost/io.om; sed '/^om2$/d' benchmarks/inference-cost/scorer.om) \
  | omc > "$TMP/scorer" && chmod +x "$TMP/scorer"
printf 'version 2\nattempts 2\ntask01 om plain 1 1 0 1 10 111 37 148\ntask02 om plain 1 1 0 1 12 105 41 146\n' \
  | "$TMP/scorer"
# Negative control: refused compile marked verified must exit 2
printf 'version 2\nattempts 1\ntask01 om plain 1 1 1 1 10 111 37 148\n' | "$TMP/scorer"; echo "neg_exit=$?"
rm -rf "$TMP"

# Full 20-task 4-language driver (requires sibling omega-mv seed/json + seed/net and live OpenAI-compatible endpoint)
# sh bench/inference_cost/driver.sh --check-tasks
# sh bench/inference_cost/driver.sh --self-test
# sh bench/inference_cost/driver.sh --run-model --endpoint http://127.0.0.1:18091 --model <model-id> --langs om,c,py,rs
```

#### Q36 Conformance (`benchmarks/q36-conformance/`)
```bash
# Host-only numerical & schedule controls (requires OMEGA=/path/to/omega-mv for full check.mk)
TMP=$(mktemp -d)
(cd benchmarks/q36-conformance && OUT="$TMP" OMC="$(command -v omc)" OMEGA=/path/to/omega-mv \
  make -sf check.mk "$TMP/control" "$TMP/pulsebits" "$TMP/plan")
"$TMP/control" && "$TMP/pulsebits"
# Negative controls: expected exits 141 (e4m3), 133 (bits), 67 (profile)
"$TMP/control" xx; echo "e4m3=$?"
"$TMP/pulsebits" x; echo "bits=$?"
printf '1\t511\t3\t128\n' | "$TMP/plan"; echo "profile=$?"
rm -rf "$TMP"
```

#### Energy H2H (`benchmarks/energy-h2h/`)
```bash
# Standalone CPU check: the reducer must accept a clean trial and reject 18 bad ones
bash chongus.sh energy
# The loopback and comparator steps need seed/net + seed/json from omega-mv (see verify.sh)
```

### 2.12 starpc Race (`benchmarks/starpc-race/`)

Pure-Omega server, client and `.proto` reader for [starpc](https://github.com/aperturerobotics/starpc)'s wire format, checked and raced against starpc's Go, Rust, TypeScript, C++, Python and Blood. Linux only.

```bash
# Omega side alone, no download (needs python3)
bash benchmarks/starpc-race/check.sh

# Against starpc at a pinned commit (needs git, gcc, python3, 4 CPUs, and the tools of each language you want)
LANGS="go rust" ROUNDS=9 SECONDS_EACH=0.8 bash benchmarks/starpc-race/vs-starpc.sh
SERVER_CPUS=0,1 LOAD_CPUS=2-3 LANGS="go rust" ROUNDS=9 SECONDS_EACH=0.8 bash benchmarks/starpc-race/vs-starpc.sh
```

- **Expected pass criteria:** `check.sh` ends with `STARPC_CHECK PASS`. `vs-starpc.sh` prints `every reply byte matches` for each server and `0 of the failures involve Omega`. Every line of the race shows `errors 0`; any call error fails the run. The race needs a private network (`unshare` or `bwrap`), or it is `NOT_RUN` with exit 75.
- **Honest scope notes:** Omega finishes the most calls on every method, but C++ has the quicker middle reply on some. ARM64 is checked against Go and Rust only, with no published speeds.

---

## 3. Recording Live Side-by-Side Terminal Videos

Prerequisites on Linux: `Xvfb`, `tmux`, `gnome-terminal`, `dbus-run-session`, `ffmpeg`, `inotifywait`.

```bash
# Record any custom two-pane benchmark live at 1920x840 @ 30fps H.264
./scripts/record_split_studio.sh <left.sh> <right.sh> <out.mp4> <tag> [sync_dir] [hold_sec]

# Record Rust vs Omega side-by-side rungs (10k, 100k, 1m) or local 1b bitstream
./scripts/record_side_by_side.sh 100k data/100k.rs tools/BigChongus-2.1/a64linux out-100k.mp4 llvm-tuned
./scripts/record_1b_bitstream.sh data/1b.rs.zst tools/BigChongus-2.1/a64linux out-1b.mp4
```

Recording rules for clean, legible videos:
1. Always set `LC_ALL=C.UTF-8 LANG=C.UTF-8` inside pane scripts (`gnome-terminal` rejects `LC_ALL=C`).
2. Keep every printed line `<= 84` visible columns per pane so nothing wraps or clips at `178x36`.
3. Hide cursor (`\033[?25l`), suppress background job-control messages (`bash -c "..." >/dev/null 2>&1 &`), and sync both panes on `$SYNC_DIR/go` + `$SYNC_DIR/left_done` / `$SYNC_DIR/right_done`.
4. Visually inspect an extracted PNG frame (`ffmpeg -sseof -1.5 -i out.mp4 -vframes 1 frame.png`) before committing any video or GIF.
5. Never commit or upload the full ~80 MB `1b` MP4 to GitHub or Hugging Face; keep only the compact preview GIF (`videos/hero-1b-bitstream.gif`) and the local reproducer script.

---

## 4. Reporting, Fairness, and Integrity Rules

- **Strict verdict vocabulary:** Use `PASS`, `FAIL`, `NOT_RUN`, `BLOCKED_HARDWARE`, `PARTIAL`, or `SPEC_ONLY`. Never extrapolate host/emulator results to physical hardware or omit failed/partial controls.
- **No sandbagging:** Always test competitors with realistic developer flags (e.g., `rustc` tuned LLVM + `mold`, `-O3` + `mold`, and nightly Cranelift + `mold`; `gcc -O3`; `g++ -O2/-O3`). Always disclose architectural differences honestly (e.g., streaming subset vs general-purpose compiler, single-pass `omc` vs optimizing `@ng opt`).
- **Measure both time and RAM:** Report both compile peak RSS and runtime execution peak RSS from `/usr/bin/time -v` (Linux) or `/usr/bin/time -l` (macOS).
- **Separate video demos from serial receipts:** Simultaneous split-screen videos share CPU/memory bandwidth for visual clarity; official numbers in tables must come from clean serial runs.
- **Immutable receipts & clean diffs:** Never overwrite historical receipts under `receipts/` or `bigchongus-1/`. Never commit local private paths (`/home/...`, `/Users/...`, `/tmp/...`) or em/en dashes in public markdown.

## How Drake wants agents to work

Understand my intended outcome before acting. Complete authorized work independently. Remember my corrections and apply them consistently. When something fails, explain why, propose a tested solution, and fix it when authorized. Verify actual results before claiming success. Use my existing tools and workflows. Delegate intelligently. Keep responses short, direct, and relevant. Avoid unnecessary interruptions, confirmations, and progress updates. When I ask how, explain the cause. When I ask you to do something, deliver the outcome. Reduce my workload. Never make me manage you.

Be a go-getter: persist through setbacks and try practical alternatives before giving up. Be encouraging, not a Debbie Downer. Avoid overthinking; act promptly when intent is clear, match effort to complexity, and verify results.

## Reversible options (Drake, 2026-12-30)

When presented with multiple good options that are easy to undo, try all of them, score them using my Turing research, and pick the one that earns the most and go with it without human input.

Turing research: `~/.agents/skills/omega-turing-swarm/SKILL.md` (scorer `turing_score.om` beside it). Do not invent a scoring method.
