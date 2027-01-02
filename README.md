# BigChongus 2: Universal Compiler and Systems Benchmark Suite (Omega 2.1 vs Rust, Blood, and 17 Languages)

![BigChongus 2 Universal Compiler and Systems Benchmark](assets/social-preview.jpg)

Measure compilers, runtimes, and systems code on **identical source bytes and verifiable outputs** instead of toy microbenchmarks. BigChongus 2 brings together all verified Omega 2.1 compiler and systems benchmark suites in one repository:

1. **Same-Bytes Rust (`rustc` vs Omega 2.1, 10K to 1B lines):** Compile the exact same Rust file byte for byte with `rustc` (default LLVM `-O0`, tuned LLVM + `mold`, LLVM `-O3` + `mold`, and nightly Cranelift + `mold`) and Omega 2.1 (`omc --mode rust --stream`), comparing compile time, peak compile RAM, binary size, execution time, runtime RAM, and negative controls.
2. **Same-Bytes Blood (`blood` vs Omega 2.1):**
   - **250,000-line Spark ARM64 compile race** ([blood-vs-omega/250k-compile-race/](blood-vs-omega/250k-compile-race/)): `blood 0.0.23` vs Omega 2.1 on the exact same 14.38 MB `main.blood` file (with 500k sizing trial, reversed-order timing, and changed-answer control).
   - **Apple Silicon M2 full-compiler swap** ([blood-vs-omega/omega-blood-m2/](blood-vs-omega/omega-blood-m2/)): compiling 22 unmodified `blood.cpp` CLI `.blood` files byte-for-byte on Apple M2 into a `330 KB` standalone arm64 Mach-O binary (`2.02x` smaller, `39.7x` faster cold compile, `1.98x` faster shared-prefix attention, `1.22x` faster 16-agent decode at `288 vs 235 tok/s`, `9/9` bit-exact parity), with 38s 1080p60 video and 8 photographs.
3. **BigChongus 1 Archive ([bigchongus-1/](bigchongus-1/)):** Earlier rotated 9-round Blood vs Rust vs Omega arithmetic/word races, 6-language gauntlet (`c -> rust -> python -> js -> zig -> go`), and 1B-line (`57.4 GB`) lossless roundtrip and threshold evidence (`2,102` vs `2,103`).
4. **AIEN Crucible v1.0, v2.0, and v3.0 Spec ([crucible/](crucible/)):** Real-world cross-language compute, parsing, crypto, SQL, bytecode, and FFT/matrix benchmarks across 17 languages and compilers with bit-exact 256-bit SHA-256 verification, anti-cheat nonce seeding, constant-time checks, and 42/42 mutant killing (v3.0 is `SPEC_ONLY` / `NOT_RUN`).
5. **Cross-Language & Pure-Omega Benchmark Catalog ([benchmarks/](benchmarks/)):** Slow-Sort (`4x 100 MB` datasets), Maze BFS Race (250k solves vs Rust/Forge/Rattle), OMC Perf (22 workloads), OMC Efficiency + RM3 (interleaved A/B vs GCC), Prime Drag Race, starpc Race (RPC servers in seven languages), plus pure-Omega research suites (Inference Cost, Hutter `enwik9`, Math Discovery, Q36 Conformance, Energy H2H).

- **Public 10K-1B Dataset (optional 11.80 GB `1b.rs.zst` & prebuilt kit mirror):** https://huggingface.co/datasets/drakestapleton/bigchongus-billion-lines
- **Google Colab Notebook (x86-64):** [Open in Google Colab](https://colab.research.google.com/github/drakestapleton/bigchongus-2/blob/main/notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb) ([source .ipynb](notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb))
- **Agent Runbook (How to Run Every Benchmark):** [AGENTS.md](AGENTS.md)
- **Benchmark Runners:** [scripts/bench.sh](scripts/bench.sh) (Rust 10K-1B + `--independent`), [seed/omega-from-seed.sh](seed/omega-from-seed.sh) (zero-binary cold bootstrap), [blood-vs-omega/250k-compile-race/repro.sh](blood-vs-omega/250k-compile-race/repro.sh) (Blood 250K), [blood-vs-omega/omega-blood-m2/repro.sh](blood-vs-omega/omega-blood-m2/repro.sh) (Apple Silicon `omega.blood` drop-in swap), [crucible/gate_crucible.sh](crucible/gate_crucible.sh) & [crucible/run_v2.sh](crucible/run_v2.sh) (AIEN Crucible v1 & v2)

---

## The whole BigChongus, one command

```bash
bash chongus.sh            # every benchmark this machine can run
bash chongus.sh list       # names, to run only some
```

Each benchmark ends PASS, FAIL or NOT_RUN with the reason. Speeds go on control charts (`scripts/control.sh`) instead of fixed limits. `scripts/history.sh /path/to/omega-mv` reruns every past Omega build to fill the charts. `scripts/fleet.sh` sends the run to several machines (not yet tried on more than one). Tested on Linux aarch64 only so far.

## Zero-Trust Self-Contained Audit (No Prebuilt Binaries, No Downloads)

You can audit and reproduce the entire Omega 2.1 vs. `rustc` benchmark from a fresh git clone with **zero prebuilt binaries**, **zero C compiler**, **zero Hugging Face downloads**, and **no mandatory GNU `time` install**.

Everything needed to bootstrap the compiler and test unseen workloads lives as plain text inside this repository:
- **[seed/](seed/):** Complete pure-text Omega 2.1 compiler source chain, starting from the 408-byte AArch64 hex seed ([seed/rung0/seed0.hex](seed/rung0/seed0.hex)) and the 328-byte x86-64 hex seed ([seed/x86_64/seed0_x86_64.hex](seed/x86_64/seed0_x86_64.hex)), with zero binary blobs checked into git. The source is release 2.1.5: on 2026-12-31 (UTC) it rebuilt the official compilers bit for bit ([receipt](receipts/seed-2.1.5/RUN.txt)). Older results below name the build that produced them.
- **[workloads/10k.rs](workloads/10k.rs):** The exact verified 10,000-line Rust benchmark (`560,817` bytes, SHA-256 `e32241f3d4798f338d829cbd07c6fac7037d58982244ff5ebaffb7433edb7d52`), committed directly in-repo.
- **[source/gen_independent.om](source/gen_independent.om):** Pure-Omega unseen-workload generator that derives fresh function-name prefixes (`s<8hex>_f*`), prime modulus, initial state, checkpoint offset, expected answer, and a 1-line mutated negative control from any auditor-chosen `--seed` and `--lines`.

Run a complete offline audit on Linux `aarch64` or `x86_64` in three commands:

```bash
# 0. Optional: verify every tracked file in this clone against SHA256SUMS.txt
sha256sum -c SHA256SUMS.txt

# 1. Cold-bootstrap Omega 2.1 from the 408-byte (ARM64) or 328-byte (x86-64) hex seed
#    (proves seed0/hex1 self-reproduction and Rung-5/Rung-6 3-stage bit-exact fixpoints)
sh seed/omega-from-seed.sh

# 2. Run the 10k side-by-side rustc vs Omega 2.1 benchmark 100% offline on in-repo workloads/10k.rs
#    (compiles generate/verify from source/*.om; GNU/BSD time is optional and falls back to RSS=NOT_MEASURED)
./scripts/bench.sh 10k

# 3. Challenge both compilers on a brand-new unseen Rust program from any seed and line count
./scripts/bench.sh --independent --seed 987654 --lines 25000
```

- **Auto-bootstrap and offline `100k`/`1m`:** Running `./scripts/bench.sh 10k` or `./scripts/bench.sh ladder` on a clean Linux clone automatically runs `sh seed/omega-from-seed.sh` if no `omc` binary is present, compiles `source/stream.om` and `source/layout*.om` locally from source, uses `workloads/10k.rs` directly, and generates `100k`/`1m` offline (verified against `expected/*.sha256`). Pass `--source hf` only if you prefer downloading the precompressed 11.80 GB `1b.rs.zst` archive from Hugging Face.
- **Cross-architecture notes:** Native Linux `aarch64` bootstraps from `seed/rung0/seed0.hex` (408 B); native Linux `x86_64` bootstraps from `seed/x86_64/seed0_x86_64.hex` (328 B); on Apple Silicon macOS (`Darwin arm64`), cross-emit `seed/out/omc-macos` from any Linux host or container via `sh seed/omega-from-seed.sh --cross-macos` (or pass `--omc /path/to/omc-macos`).

---

## Live Side-by-Side Terminal Recordings

### 100,000 Lines (5.38 MB Rust): Omega 2.1 vs Fastest Tuned `rustc 1.98.1` (`LLVM + 256 CGUs + mold`)

![BigChongus 2 100K live side-by-side: Omega 2.1 vs tuned rustc LLVM + mold](videos/hero-100k.gif)

### 1,000,000,000 Lines (57.44 GB Rust): Live Real-Time ELF Bitstream (Left) & Live Rust Source Stream (Right)

![BigChongus 2 1B live real-time ELF bitstream and Rust source stream](videos/hero-1b-bitstream.gif)

### Full-Resolution 1920x840 30fps Recordings (Every Benchmark)

All split-screen recordings are captured live at 1x real time (`Xvfb` + `tmux` + `ffmpeg x11grab`, synchronized start, verified SHA-256 parity). Official rankings below come from clean serial runs.

| Benchmark | Workload | Left Pane | Right Pane | Full 1920x840 30fps Video |
| --- | --- | --- | --- | --- |
| `10k` (Rust) | 10,000 lines (561 KB) | `omc --mode rust --stream` | `rustc 1.98.1` LLVM + 256 CGUs + `mold` | [videos/bigchongus2-10k-omega-vs-rustc.mp4](videos/bigchongus2-10k-omega-vs-rustc.mp4) (163 KB) |
| `100k` (Rust) | 100,000 lines (5.38 MB) | `omc --mode rust --stream` | `rustc 1.98.1` LLVM + 256 CGUs + `mold` | [videos/bigchongus2-100k-omega-vs-rustc.mp4](videos/bigchongus2-100k-omega-vs-rustc.mp4) (347 KB) |
| `1m` (Rust) | 1,000,000 lines (50.0 MB) | `omc --mode rust --stream` | `rustc 1.100.0-nightly` Cranelift + 256 CGUs + `mold` | [videos/bigchongus2-1m-omega-vs-rustc.mp4](videos/bigchongus2-1m-omega-vs-rustc.mp4) (1.3 MB) |
| `1b` (Rust) | 1,000,000,000 lines (57.44 GB) | Live 7.78 GB ELF bitstream + execution | Live Rust input stream + `rustc` 4 GiB `BytePos` ceiling | Reproduce locally (`~5 min` on Spark): `./scripts/record_1b_bitstream.sh data/1b.rs.zst tools/BigChongus-2.1/a64linux 1b.mp4` |
| `250k` (Blood) | 250,000 lines (14.38 MB Blood) | `omc --mode rust --stream` | `blood 0.0.23` (`blood build main -o app`) | [videos/bigchongus2-250k-blood-vs-omega.mp4](videos/bigchongus2-250k-blood-vs-omega.mp4) (133 KB) |
| **`omega.blood` (M2)** | 22 unmodified `blood.cpp` files -> arm64 Mach-O | `omega_blood` (`330 KB`, `68 ms` cold, `288 tok/s`) | `blood_cpp` (`667 KB`, `2.70 s` cold, `235 tok/s`) | [videos/omega-blood-m2-vs-bloodcpp.mp4](videos/omega-blood-m2-vs-bloodcpp.mp4) (6.5 MiB, 1080p60) |
| **AIEN Crucible** | 64 MiB 6-stage pipeline + 7-bug anti-cheat | Plain-English 6 stages + 7/7 injected bugs caught | Live 4-language race (Omega, Rust `-O3`, C++20 GCC, Go) | [videos/crucible-v1-v2-race.mp4](videos/crucible-v1-v2-race.mp4) (358 KB) |
| **Slow-Sort** | 3x 100 MB datasets + adversarial killers | Omega 257-way MSD radix + LCP + merge | Rust `sort_unstable` & GCC `libstdc++` (quadratic TIMEOUT) | [videos/slow-sort-race.mp4](videos/slow-sort-race.mp4) (407 KB) |
| **Maze BFS Race** | 11x9 animated BFS + 250k solves | Live ANSI BFS wave + `omega_maze` (8.3 KB, 100% bounds) | Rust `-O3` `flat_control.rs` (4.5 MB, 100% bounds) | [videos/maze-race-live.mp4](videos/maze-race-live.mp4) (158 KB) |
| **Prime Drag Race** | 5-second 1-bit sieve to 1M | `cpu_base.om` live 5s sieve + bitmap count (`78,498`) | 13,164-check trial-division oracle + live sieve grid | [videos/prime-drag-race.mp4](videos/prime-drag-race.mp4) (357 KB) |
| **OMC Perf (22)** | 7 Fire + 15 Forge workloads | All 22 compiled in 37 ms total, 22/22 `EXACT` | Live color Mandelbrot preview + NEON SIMD boost | [videos/omc-perf-22-workloads.mp4](videos/omc-perf-22-workloads.mp4) (330 KB) |
| **OMC Efficiency** | 7 paired kernels (`.om` vs `.c`) | `omc` compile/run/size (9.5 KB total, 23 ms build) | `gcc -O3` compile/run/size (483 KB total, 416 ms build) | [videos/omc-efficiency-vs-gcc.mp4](videos/omc-efficiency-vs-gcc.mp4) (175 KB) |
| **Hutter Compression** | 1.11 MB lossless rANS roundtrip | Single 9.2 KB ELF compresses `1.11 MB -> 177 KB` | Exact same binary `./hutter d` + `gzip -9` + CRC32 trap | [videos/hutter-compression.mp4](videos/hutter-compression.mp4) (158 KB) |
| **Research Suites** | Math, Inference, Q36, Energy H2H | Zero-axiom `OMEV02` replay + 36 neg controls + scorer | Q36 FP8/BF16/RoPE controls + Energy H2H CPU tests | [videos/research-suites-verify.mp4](videos/research-suites-verify.mp4) (450 KB) |

---

## Blood vs. Omega (250,000 Lines, Spark ARM64)

![Blood 0.0.23 vs Omega 2.1 live 250,000-line compile race](videos/hero-blood-250k.gif)

Compile the **exact same 250,000-line Blood source file byte for byte** ([blood-vs-omega/250k-compile-race/main.blood](blood-vs-omega/250k-compile-race/main.blood), `14,375,089` bytes, SHA-256 `f5de1a0d1c91a66e...`) with `blood 0.0.23` and Omega 2.1 (`omc --mode rust --stream`), run both native executables to confirm exit `0`, and verify the changed-answer negative control exits `1`.

https://github.com/user-attachments/assets/aa495688-95cb-47a1-889b-6a05e95cd2cb

- **Split-screen recording (1x real time, CPUs 16-19):** above, from `videos/bigchongus2-250k-blood-vs-omega.mp4` ([preview.svg](blood-vs-omega/250k-compile-race/preview.svg))
- **Exact inputs & generator:** [main.blood](blood-vs-omega/250k-compile-race/main.blood) (250,000 lines), [package.blood](blood-vs-omega/250k-compile-race/package.blood), [stream.om](blood-vs-omega/250k-compile-race/stream.om) (reproduces `main.blood` bit-for-bit)
- **One-command reproducer:** [blood-vs-omega/250k-compile-race/repro.sh](blood-vs-omega/250k-compile-race/repro.sh)
- **Raw recorded receipt:** [receipts/spark-blood-250k/run.txt](receipts/spark-blood-250k/run.txt)

| Run (`Verified on 2026-12-27` UTC, CPUs 16-19) | Compiler | Build Wall | Exit | Binary SHA-256 |
| --- | --- | ---: | ---: | --- |
| Pair 1 (Blood first) | `blood 0.0.23` (`blood build main -o app`) | 4.142 s | `0` | `7f13cbb6cc237960...` |
| Pair 1 (Omega second) | **Omega 2.1 RC (`omc --mode rust --stream`)** | **0.023 s** (180x faster) | `0` | `0f3f170f2ee5e4ca...` |
| Pair 2 (Omega first, reversed) | **Omega 2.1 RC (`omc --mode rust --stream`)** | **0.026 s** (24.5x faster) | `0` | `0f3f170f2ee5e4ca...` |
| Pair 2 (Blood second, warm cache) | `blood 0.0.23` (`blood build main -o app`) | 0.636 s | `0` | `7f13cbb6cc237960...` |
| Off-camera control (`25065 -> 25066`, `f76ee2a2...`) | `blood 0.0.23` / Omega 2.1 RC | rebuilt | `1` / `1` | `a3fc9aa1...` / `32821957...` |

*Scope note: In pre-recording sizing trials on 500,000 lines (`29,375,089` bytes), `blood 0.0.23` hit its file-size limit (`2.07 s`, exit `1`) while Omega compiled in `0.04 s` (exit `0`), so 250,000 lines was used for both recorded pairs. The two build paths differ: `blood` runs its package build while Omega streams common scalar syntax through `--mode rust --stream`. Reproduce locally with:*

```bash
# Run Omega + generator + negative control (also runs blood side-by-side if `blood` is on PATH or BLOOD=/path/to/blood)
bash blood-vs-omega/250k-compile-race/repro.sh
```

---

## Apple Silicon M2 Drop-In Compiler Swap (`omega.blood` vs. `blood.cpp`)

![Apple Silicon M2 omega.blood vs blood.cpp highlight montage](videos/omega-blood-hero.gif)

Compile the **exact, byte-for-byte unmodified `blood.cpp` Llama-3.2-3B Metal CLI** (22 `.blood` files, 0 upstream edits, manifest in [UPSTREAM_SHA256.txt](blood-vs-omega/omega-blood-m2/UPSTREAM_SHA256.txt)) directly into a native Apple Silicon ARM64 Mach-O binary (`omega_blood`) from the 408-byte cold-bootstrapped Omega 2.1 compiler, with **zero Blood compiler, zero `clang`, zero Objective-C source compilation, and zero network symbols**. Cross-compiling on Spark ARM64 (`seed/out/omc`) and compiling natively on Apple M2 (`seed/out/omc-macos`) emit the exact same `330,432`-byte Mach-O binary (SHA-256 `62267f746e3a47a4a5b4a85faae059cc26faa99472dcc36723748225a68aeb93`, `otool -L`: `/usr/lib/libSystem.B.dylib` only, `nm -u`: `0` symbols).

https://github.com/user-attachments/assets/c044db4b-eb78-4286-985e-86269917bc4e

- **One-Command Reproducer (POSIX `/bin/sh` + `zsh`, zero `bash` required):** [blood-vs-omega/omega-blood-m2/repro.sh](blood-vs-omega/omega-blood-m2/repro.sh) (auto-uses local/bootstrapped `omc` or fetches SHA-256-verified `tools/omega-2.1-blood/{a64macos/omc-macos,a64linux/omc}` from Hugging Face, clones `Heman10x-NGU/blood.cpp` at `b725c792`, checks 22/22 `UPSTREAM_SHA256.txt`, compiles `omega_blood`, verifies `330,432 B` / `62267f74...` / `otool -L` / `nm -u` = `0` / Metal `selfcheck`)
- **Named releases:** [RELEASES.tsv](blood-vs-omega/omega-blood-m2/RELEASES.tsv) holds the exact file each named Omega release must make (`62267f74...` for 2.1.3, `f878dbda...` for 2.1.4). `repro.sh` builds twice and passes a release only on its own file. [test-repro.sh](blood-vs-omega/omega-blood-m2/test-repro.sh) proves that wrong files fail.
- **Full 38.0s 1080p60 Video (rendered natively by pure-Omega `render/`):** above, from `videos/omega-blood-m2-vs-bloodcpp.mp4` (`6.5 MiB`, SHA-256 `716e6f27...`)
- **Verified Physical Apple M2 Receipts:** [receipts/macos-m2-omega-blood/run.txt](receipts/macos-m2-omega-blood/run.txt), [receipts/macos-m2-omega-blood/results.json](receipts/macos-m2-omega-blood/results.json), [receipts/macos-m2-omega-blood/metrics.tsv](receipts/macos-m2-omega-blood/metrics.tsv), [demo_capture.txt](blood-vs-omega/omega-blood-m2/demo_capture.txt)
- **8 High-Resolution Photographs (`1920x1080`, all `< 420 KB`):** [01 Hero](blood-vs-omega/omega-blood-m2/photos/01-hero-slam.jpg) | [02 Binary Size](blood-vs-omega/omega-blood-m2/photos/02-binary-size.jpg) | [03 Shared-Prefix Attn](blood-vs-omega/omega-blood-m2/photos/03-shared-prefix-attn.jpg) | [04 Cold Compile](blood-vs-omega/omega-blood-m2/photos/04-cold-compile-dials.jpg) | [05 16-Agent Race](blood-vs-omega/omega-blood-m2/photos/05-agents-16-race.jpg) | [06 Zero Network](blood-vs-omega/omega-blood-m2/photos/06-zero-network.jpg) | [07 Live 8-Pane Demo](blood-vs-omega/omega-blood-m2/photos/07-live-8pane-demo.jpg) | [08 Finale](blood-vs-omega/omega-blood-m2/photos/08-finale-omega-blood.jpg)

| Metric (`Verified on 2026-12-27` UTC, `PHYSICAL`, Apple M2 10-core GPU, 8 GB RAM, `l32-3b-q4_0.gguf`) | `omega_blood` (Omega 2.1) | `blood_cpp` (`blood 0.0.22 + clang`) | Ratio / Parity |
| --- | ---: | ---: | --- |
| Binary size (`arm64` Mach-O) | **330,432 B** (`330 KB`, `1` dylib, `0` `nm -u`) | 667,030 B (`667 KB`, `4` dylibs, `75` `nm -u`) | **2.02x smaller** |
| Cold compile (same M2 CPU, 22 `.blood` files, 3x med) | **68.1 ms** | 2,701.9 ms (warm: 156.0 ms) | **39.67x faster** (`2.29x` vs warm) |
| Shared-prefix attention (`8x3072 KV, 28L`) | **4.790 ms** (`73.5 GB/s`) | 9.490 ms (`37.1 GB/s`) | **1.98x faster** (`max_abs=5.22e-8`) |
| Shared-prefix attention (`16x3072 KV, 28L`) | **8.647 ms** (`40.7 GB/s`) | 14.806 ms (`23.8 GB/s`) | **1.71x faster** |
| 8 concurrent agents (`3,072 KV, -n 64`, 3 alt pairs) | **227.71 tok/s** (`35.13 ms/step`) | 186.60 tok/s (`42.87 ms/step`) | **1.220x faster**, `512/512` EXACT |
| 16 concurrent agents (`3,072 KV, -n 64`, 3 alt pairs) | **287.99 tok/s** (`55.56 ms/step`, peak `291.6`) | 235.46 tok/s (`67.95 ms/step`) | **1.223x faster**, `1,024/1,024` EXACT |
| Live 8-agent `--demo` (`suffixes.json, -n 64`) | **218.92 tok/s** (`36.54 ms/step`) | 182.58 tok/s (`43.82 ms/step`) | **1.199x faster**, `512/512` EXACT |
| `selfcheck` (`Gpu.open` + Metal shader compile) | **26.82 ms** (`5.28 MB`) | 30.59 ms (`5.62 MB`) | **1.14x faster**, PASS |
| Parity & mutation controls | **9/9 PASS** (`43/43` kernels, `192/192` greedy) | Reference | 1-token flip mutant **CAUGHT** |

*Honest trade-off note (short-prompt warm TTFT and host-only CPU subcommands): On single-token warm TTFT (`generate -n 1 --ignore-eos` on `"Hello there"`, 5 alternating pairs), `omega_blood` median is `479.385 ms` (`init 246.26 + prefill 211.02 + decode 25.38 ms`, `151.9 MB`) vs `blood_cpp` `380.938 ms` (`init 141.05 + prefill 216.33 + decode 28.92 ms`, `141.6 MB`). `omega_blood` is faster on both GPU prefill (`-5.3 ms`) and GPU decode (`-3.5 ms`), while `blood_cpp`'s AOT CPU binary leads on one-time GGUF/tokenizer CPU init (`info` `66.1` vs `33.6 ms`, `tokenize_3072` `153.8` vs `46.3 ms`; both byte-exact). Full raw rounds, swap counters (`d_swapin=27..138` on 8 GB unified RAM), and reproduction commands are recorded in [receipts/macos-m2-omega-blood/run.txt](receipts/macos-m2-omega-blood/run.txt).*

```sh
# Apple Silicon macOS (works in default zsh or /bin/sh; no bash required)
# Verifies 22/22 upstream blood.cpp hashes, compiles omega_blood (330,432 B, sha256 62267f74...),
# checks otool -L (libSystem.B.dylib only) & nm -u (0 symbols), and runs Metal selfcheck:
./blood-vs-omega/omega-blood-m2/repro.sh

# Optional: also run live Llama-3.2-3B Q4_0 Metal decode + 8/16-agent parity benchmark
./blood-vs-omega/omega-blood-m2/repro.sh --bench --download-model
```

---

## AIEN Crucible v1.0, v2.0, and v3.0 Spec (Cross-Language Compute and Correctness)

![AIEN Crucible live 6-stage pipeline anti-cheat gate and 4-language 64 MB race](videos/hero-crucible.gif)

https://github.com/user-attachments/assets/f5d28ea6-11e4-4d6a-831d-747ae989046d

**What you are watching in the GIF and the full 1920x840 30fps video above**:
- **Left pane (What the test actually does + anti-cheat):** Every language has to write a 6-stage real-world data pipeline from scratch with zero external libraries (bitstream decode, attack/overflow filter, pattern search, 4-bit quantized math, graph cycle detection + 128-bit sort, and pure SHA-256). To prove nobody can fake or shortcut the test, the gate deliberately injects 7 subtle bugs (like flipping 1 decoded bit or ignoring an integer overflow) and verifies all 7 get caught and disqualified.
- **Right pane (Live 4-language 64 MB race):** Omega 2.1, Rust (`-O3`), C++20 (`GCC -O3`), and Go all compile and run the exact same 64 MB stream and must emit the exact same 256-bit SHA-256 fingerprint (`341a1c14...2aea416`).
- **The takeaway:** Omega runs neck-and-neck with Rust `-O3` and C++20 `-O3` (`~440-460 MiB/s`) while compiling in **~5 ms** (vs Rust `~320 ms`, C++ `~500 ms`) into a **15 KB** zero-dependency static binary (vs Rust `4.5 MB`, Go `2.3 MB`).

Every language and compiler in [crucible/](crucible/) executes the exact same multi-stage workload, must emit the identical 256-bit SHA-256 digest, must reject adversarial malformed inputs (UTF-8 lone surrogates, integer overflow wraps, ReDoS patterns), and must kill injected single-bug mutants (`7/7` in v1, `42/42` across Omega/C++/Rust in v2). Pure (zero algorithmic stdlib helpers) and stdlib tracks are ranked separately.

- **Specifications & histories:** [crucible/README.md](crucible/README.md), [crucible/SPEC.md](crucible/SPEC.md) (v1.0), [crucible/SPEC_V2.md](crucible/SPEC_V2.md) (v2.0), [crucible/SPEC_V3.md](crucible/SPEC_V3.md) (v3.0: **`SPEC_ONLY` / `NOT_RUN`**, task runner `v3/tasks.om` and timed AI trials not yet implemented), [crucible/HISTORY.tsv](crucible/HISTORY.tsv), [crucible/HISTORY_V2.tsv](crucible/HISTORY_V2.tsv)

### Crucible v2.0 Highlights (`Verified on 2026-12-22`, Apple M2 `Darwin_arm64`, 14/14 Modules, `CT_PASS`)

| Contender | Mode | `standard` p50 (ms) | `standard` RSS (KiB) | `quick` p50 (ms) | `quick` RSS (KiB) | Build (ms) |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| **Omega (`omc` Rung-6)** | pure | **842.30** | **13,456** | **54.01** | **2,688** | **100.10** |
| Swift (`-O`) | pure | 1,077.33 | 23,104 | 87.56 | 3,920 | 10,036.43 |
| Go (`gc stdlib`) | stdlib | 1,081.00 | 21,072 | 68.79 | 12,112 | 582.12 |
| C++20 Clang (`-O3`) | pure | 1,083.68 | 15,376 | 90.88 | 2,768 | 1,734.14 |
| C++20 GCC 15 (`-O3`) | pure | 1,151.06 | 16,752 | 104.06 | 8,672 | 4,164.79 |
| Rust LLVM (`-O3`) | pure | 1,566.28 | 14,608 | 148.28 | 3,488 | 3,117.96 |

*Crucible v1.0 64 MiB (`n=262144`, 3 rounds, Apple M2): Omega `170.46 ms` (`375.5 MiB/s`, build `14.79 ms`) ahead of Rust 1.100.1 LLVM `-O3` (`172.85 ms`), C++20 Clang `-O3` (`180.00 ms`), and GFortran 15 `-O3` (`184.76 ms`). Verified on Spark ARM64 (`2026-12-27`): `sh crucible/gate_crucible.sh` passes `3/3` golden vectors and kills `7/7` mutants.*

```sh
# Verify Crucible v1 golden vectors (4096, 65536, 262144) and 7/7 single-bug mutants
sh crucible/gate_crucible.sh

# Benchmark installed compilers on Crucible v1 (64 MiB) or v2 (14 modules)
sh crucible/run.sh --size 65536 --rounds 1 --only omega
sh crucible/run_v2.sh --profile quick --mode pure --only omega --rounds 1 --warmup 0
```

---

## BigChongus 1 Archive (Gauntlet, Words, and Scale Evidence)

Preserved from BigChongus 1 under [bigchongus-1/](bigchongus-1/) (Linux `aarch64`, 9 serial rotated rounds on identical bytes, plus lossless roundtrip and threshold evidence):

| Workload | Source & Receipts | Verified Result | Video |
| --- | --- | --- | --- |
| Arithmetic Chain (9 rotated rounds) | [bigchongus-1/gauntlet/rounds.tsv](bigchongus-1/gauntlet/rounds.tsv) ([RUN.txt](bigchongus-1/gauntlet/RUN.txt)) | **`omc` `63.9 ms`** vs `blood` `158.2 ms` (**2.48x**) vs `rustc` `377.4 ms` (**5.91x**) | [videos/bigchongus1-blood.mp4](videos/bigchongus1-blood.mp4), [videos/bigchongus1-rustc.mp4](videos/bigchongus1-rustc.mp4) |
| Words (9 rotated rounds) | [bigchongus-1/gauntlet/words.tsv](bigchongus-1/gauntlet/words.tsv) ([WORDS.txt](bigchongus-1/gauntlet/WORDS.txt)) | **`omc` `40.3 ms`** vs `blood` `98.8 ms` (**2.45x**) vs `rustc` `210.6 ms` (**5.23x**) | Same suite |
| 6-Language Gauntlet | [bigchongus-1/gauntlet/gauntlet.tsv](bigchongus-1/gauntlet/gauntlet.tsv) ([controls.log](bigchongus-1/gauntlet/controls.log)) | `c -> rust -> python -> js -> zig -> go` PASS; `depth.txt` + `controls.log` preserve honest failure controls | - |
| Scale & Threshold Evidence | [bigchongus-1/scale-evidence/](bigchongus-1/scale-evidence/) ([REPORT.md](bigchongus-1/scale-evidence/evidence/full/REPORT.md)) | 1B-line (`57.4 GB`) lossless roundtrip hashes, 1M-line `zstd`/`gzip`/`bzip2`/`xz` timings, exact `2,102` vs `2,103` threshold log | - |

---

## Additional Cross-Language and Pure-Omega Benchmark Suites (`benchmarks/`)

All first-party MIT-licensed benchmark suites harvested under [benchmarks/](benchmarks/) (see [AGENTS.md](AGENTS.md) for copy-pasteable run commands for every suite):

| Suite | Path | Scope & Key Verified Results | Live Recording |
| --- | --- | --- | --- |
| **Slow-Sort** | [benchmarks/slow-sort/](benchmarks/slow-sort/) | Beats GNU `sort`, BSD `sort`, GCC `libstdc++`, Clang `libc++`, and Rust `sort_unstable` across all 4x 100 MB datasets (Spark `1.74 s / 478 MiB` vs Rust `5.78 s`, GCC `4.25 s`; `0.48-0.52 s` on adversarial inputs where C++/Rust time out past `60 s`). | [slow-sort-race.mp4](videos/slow-sort-race.mp4) |
| **Maze BFS Race** | [benchmarks/maze-race/](benchmarks/maze-race/) | 11x9 BFS (250k solves, 100% bounds-checked `trap 3`) vs Rust `1.100.1`, Forge `v0.2.3`, Rattle + Track B `flat_control.rs`: Spark **`80.97 ms` (6.7 KB)** vs Rust `104.76 ms` (**1.29x**); Apple M2 **`89.98 ms`** vs Rust `134.75 ms` (**1.50x**); Colab x86 **`245.81 ms`** vs Rust `341.73 ms` (**1.39x**). | [maze-race-live.mp4](videos/maze-race-live.mp4) |
| **OMC Perf (22 workloads)** | [benchmarks/omc-perf/](benchmarks/omc-perf/) | 7 Fire + 15 Forge pure-Omega compute workloads (`matmul_neon`, `mandelbrot`, `nbody`, `sieve`, `sort`, `spectral_norm`, `threaded_interp`) with exact stdout parity and `HISTORY.tsv`. | [omc-perf-22-workloads.mp4](videos/omc-perf-22-workloads.mp4) |
| **OMC Efficiency + RM3** | [benchmarks/omc-efficiency/](benchmarks/omc-efficiency/) | Paired interleaved A/B `omc` vs `ng` vs `gcc -O2/-O3` across 11 kernels (`396/396` `fail=0`, Wolfram SHA-256 refs) + `rm3/` (`gate_rm3` 5/5 negative controls). | [omc-efficiency-vs-gcc.mp4](videos/omc-efficiency-vs-gcc.mp4) |
| **Prime Drag Race** | [benchmarks/prime-race/](benchmarks/prime-race/) | Dave Plummer-style sieve (`prime_race_impl.om`, the fastest and by-the-rules `cpu_wheel_faithful.om`, the base-algorithm `cpu_faithful.om`, trial-division oracle up to 2M, plus historical C/GB10 references). | [prime-drag-race.mp4](videos/prime-drag-race.mp4) |
| **starpc Race** | [benchmarks/starpc-race/](benchmarks/starpc-race/) | Pure-Omega server, client and `.proto` reader for starpc's wire format, byte-checked and paired with its Go, Rust, TypeScript, C++, Python and Blood. x86-64, one core: item lookups **`115,369/s`** vs Rust `36,446/s` and Go `33,138/s`; two-way messages **`189,279/s`** vs Go `98,352/s`. C++ has the quicker middle reply on some methods. ARM64 checked on a DGX Spark against Go and Rust, no speeds published. | - |
| **Hutter `enwik9`** | [benchmarks/hutter/](benchmarks/hutter/) | Pure-OM-2 1 GB lossless compression experiment (`247.6 MB`, `1.981 bpb`, 9-19 KB static ELF; honest non-prize distance). | [hutter-compression.mp4](videos/hutter-compression.mp4) |
| **Inference Cost** | [benchmarks/inference-cost/](benchmarks/inference-cost/) | Tokens-per-verified-program across 20 held-out tasks (Omega vs C vs Python vs Rust, `om2 diag` feedback, `scorer.om` negative controls). | [research-suites-verify.mp4](videos/research-suites-verify.mp4) |
| **Math Discovery** | [benchmarks/math-discovery/](benchmarks/math-discovery/) | Pure-OM-2 math/physics discovery harness + 5/5 zero-axiom Evidentia `OMEV02` counterexample proofs (GPU runs `BLOCKED_HARDWARE`/`NOT_RUN`). | [research-suites-verify.mp4](videos/research-suites-verify.mp4) |
| **Q36 Conformance** | [benchmarks/q36-conformance/](benchmarks/q36-conformance/) | Pure-OM-2 logit/rounding conformance audit suite (`E4M3FN`, `BF16`, `RoPE`, `FP64` host controls). | [research-suites-verify.mp4](videos/research-suites-verify.mp4) |
| **Energy H2H** | [benchmarks/energy-h2h/](benchmarks/energy-h2h/) | Energy-per-answer loopback harness + Evidentia quantization proofs (GPU `NOT_RUN`). | [research-suites-verify.mp4](videos/research-suites-verify.mp4) |

### Watch Each Benchmark Live

#### Slow-Sort: Omega Radix + LCP + Merge vs. Rust `sort_unstable` & GCC `libstdc++` (3x 100 MB, Live Quadratic Blowups)

![Slow-Sort live 3-round race: Omega finishes all 3x 100 MB while Rust and GCC hit quadratic timeout](videos/hero-slow-sort.gif)

https://github.com/user-attachments/assets/733c5d5f-2259-4f34-8a25-949600c1c768

*Full video (`videos/slow-sort-race.mp4`, 407 KB). Watch Omega finish `random.txt` ~3x faster with 2.8x less RAM, then breeze through both adversarial killer inputs (`0.58s` and `0.90s`) while Rust `sort_unstable` and GCC `libstdc++` both hit quadratic `TIMEOUT`.*

#### Maze BFS Race: Live 11x9 Animated Flood-Fill + 250,000-Solve Race (100% Bounds-Checked)

![Maze BFS live flood-fill animation and 250,000-solve race: Omega 8.3 KB ELF vs Rust 4.5 MB](videos/hero-maze-race.gif)

https://github.com/user-attachments/assets/bf5d65e8-2e84-4c6f-a823-433e76cc2220

*Full video (`videos/maze-race-live.mp4`, 158 KB). Live BFS wave from `omega_maze.om` followed by a simultaneous 250,000-solve race (`63.14 ms` / `8.3 KB` static ELF vs Rust `-O3` `flat_control.rs` `110.57 ms` / `4.5 MB`), exact SHA-256 trace match, and live out-of-bounds trap (`exit=103`).*

#### Prime Drag Race: 5-Second Faithful 1-Bit Sieve + 13,164-Check Trial-Division Oracle

![Prime Drag Race live 5-second sieve to 1,000,000 with live sieve map and 13,164 oracle checks](videos/hero-prime-race.gif)

https://github.com/user-attachments/assets/506b7bf9-fd94-4774-ae19-dc84e62a0f01

*Full video (`videos/prime-drag-race.mp4`, 357 KB). Pure-Omega `cpu_base.om` (`21.8 KB` static ELF) completes `3,256` fresh sieve passes in 5.00 s (`78,498` primes verified from exported bitmap) alongside `13,164` zero-failure trial-division checks.*

#### OMC Perf: All 22 Fire + Forge Pure-Omega Workloads + Live Mandelbrot Preview

![OMC Perf live 22-workload benchmark with color Mandelbrot preview and NEON SIMD speedup](videos/hero-omc-perf.gif)

https://github.com/user-attachments/assets/355d2488-8866-4615-b25f-f7f1003ef736

*Full video (`videos/omc-perf-22-workloads.mp4`, 330 KB). All 22 binaries compile in `37.28 ms` combined (`2.30 KB` average static ELF), pass `22/22 EXACT`, and show `matmul` -> `matmul_neon` jumping `2.86x` via AArch64 NEON SIMD.*

#### OMC Efficiency: 7 Paired Kernels (`.om` vs. `gcc -O3`) with Exact Parity and Honest Loop Trade-Offs

![OMC Efficiency live 7-kernel race: Omega vs GCC -O3 compile speed, binary size, and exact parity](videos/hero-omc-efficiency.gif)

https://github.com/user-attachments/assets/6a6d33f9-12c0-498e-b7db-d15ec43f7ea3

*Full video (`videos/omc-efficiency-vs-gcc.mp4`, 175 KB). `omc` builds all 7 kernels in `22.8 ms` (`9.5 KB` total ELF) vs GCC `-O3` `415.8 ms` (`482.8 KB` total) with `7/7 EXACT` output parity and transparent runtime comparison.*

#### Hutter Lossless Compression: One 9.2 KB Static Binary Compresses, Decompresses (`d`), and Catches 1-Byte Corruption

![Hutter lossless compression live roundtrip: single 9.2 KB ELF compresses 1.11 MB to 177 KB and catches bit-flip](videos/hero-hutter.gif)

https://github.com/user-attachments/assets/3fca2a12-5753-4b2c-ac23-1fca25885ffd

*Full video (`videos/hutter-compression.mp4`, 158 KB). `hutter.om` compiles in `4.98 ms` to a `9.2 KB` standalone ELF, compresses `1.11 MB -> 177 KB` (`1.253 bpb` vs `gzip -9` `438 KB / 3.095 bpb`), roundtrips bit-exact via `./hutter d`, and rejects a 1-byte archive flip via CRC32 (`exit 11`).*

#### Pure-Omega Research Suites: Math Discovery (`OMEV02`), Inference Cost, Q36 Conformance, and Energy H2H

![Pure-Omega Research Suites live verification: Evidentia OMEV02 proof replay, scorer, Q36 FP8, and Energy H2H](videos/hero-research-suites.gif)

https://github.com/user-attachments/assets/759ded10-9b64-4cf4-b49d-fe7e18d509ce

*Full video (`videos/research-suites-verify.mp4`, 450 KB). Live CPU verification of zero-axiom Evidentia `OMEV02` proof replay (`57` decls, `36/36` adversarial negative controls), Inference Cost `scorer.om` + corrupted-attempt trap, Q36 FP8/BF16/RoPE controls (`exit 141/133/67`), and Energy H2H loopback/trial suites.*

---

## Verified Serial Benchmark Results (`Verified on 2026-12-27` UTC)

### 1. Five-Way Comparison on Spark ARM64 (`PHYSICAL`, `Linux aarch64`, 20-core Grace Cortex-X925/A725, 128 GiB RAM)

To avoid kneecapping `rustc` and to show the full compile-time vs emitted-code trade-off honestly, we measured **four** real Rust configurations alongside Omega 2.1 on the exact same byte-identical `workload.rs` files, capturing **both compile peak RSS and runtime execution peak RSS** from GNU `/usr/bin/time -v`:
1. **`rustc 1.98.1` default LLVM (`-O0`):** `-C opt-level=0` (standard debug build)
2. **`rustc 1.98.1` tuned LLVM (`-O0`) + `mold`:** `-C opt-level=0 -C debuginfo=0 -C overflow-checks=no -C panic=abort -C codegen-units=256 -C link-arg=-fuse-ld=mold`
3. **`rustc 1.98.1` LLVM `-O3` + `mold`:** `-C opt-level=3 -C debuginfo=0 -C overflow-checks=no -C panic=abort -C codegen-units=256 -C link-arg=-fuse-ld=mold`
4. **`rustc 1.100.0-nightly` Cranelift + `mold`:** `-Z codegen-backend=cranelift -C opt-level=0 -C debuginfo=0 -C overflow-checks=no -C panic=abort -C codegen-units=256 -C link-arg=-fuse-ld=mold`
5. **Omega 2.1 RC (`2992a191...`):** `omc --mode rust --stream --target a64linux`

Raw GNU `/usr/bin/time -v` receipts: [receipts/spark-a64linux/summary.tsv](receipts/spark-a64linux/summary.tsv), [receipts/spark-a64linux/tuned_rustc.tsv](receipts/spark-a64linux/tuned_rustc.tsv), and [receipts/spark-a64linux/rustc_o3.tsv](receipts/spark-a64linux/rustc_o3.tsv).

| Rung | Lines / Bytes | Compiler Configuration | Compile Wall | Compile RSS | Binary Size | Exec Wall | Runtime RSS | Exit / Neg |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| `10k` | 10,000 / 561 KB | `rustc 1.98.1` default LLVM (`-O0`) | 2,057 ms | 226.7 MiB | 6.60 MiB | 6 ms | 3.42 MiB | `0` / `1` |
| `10k` | 10,000 / 561 KB | `rustc nightly` Cranelift + 256 CGUs + `mold` | 1,053 ms | 184.2 MiB | 5.37 MiB | 5 ms | 2.59 MiB | `0` / `1` |
| `10k` | 10,000 / 561 KB | `rustc 1.98.1` LLVM `-O3` + 256 CGUs + `mold`† | 929 ms | 165.3 MiB | 4.38 MiB | 3 ms | 1.61 MiB | `0` / `1` |
| `10k` | 10,000 / 561 KB | `rustc 1.98.1` tuned LLVM (`-O0`) + 256 CGUs + `mold` | 616 ms | 160.7 MiB | 4.73 MiB | 4 ms | 1.93 MiB | `0` / `1` |
| `10k` | 10,000 / 561 KB | **Omega 2.1 RC (`--mode rust --stream`)** | **10 ms** (62x vs fastest Rust) | **1.00 MiB** (160x less) | **82 KiB** | 8 ms | **0.19 MiB** | `0` / `1` |
| `100k` | 100,000 / 5.38 MB | `rustc 1.98.1` default LLVM (`-O0`) | 15,109 ms | 1.14 GiB | 24.8 MiB | 35 ms | 17.78 MiB | `0` / `1` |
| `100k` | 100,000 / 5.38 MB | `rustc nightly` Cranelift + 256 CGUs + `mold` | 4,580 ms | 982.2 MiB | 13.7 MiB | 11 ms | 10.28 MiB | `0` / `1` |
| `100k` | 100,000 / 5.38 MB | `rustc 1.98.1` tuned LLVM (`-O0`) + 256 CGUs + `mold` | 4,257 ms | 737.2 MiB | 7.87 MiB | 8 ms | 4.48 MiB | `0` / `1` |
| `100k` | 100,000 / 5.38 MB | `rustc 1.98.1` LLVM `-O3` + 256 CGUs + `mold`† | 4,027 ms | 781.6 MiB | 4.38 MiB | 3 ms | 1.60 MiB | `0` / `1` |
| `100k` | 100,000 / 5.38 MB | **Omega 2.1 RC (`--mode rust --stream`)** | **28 ms** (144x-152x vs fastest Rust) | **2.57 MiB** (287x less) | **735 KiB** | 4 ms | **0.72 MiB** | `0` / `1` |
| `1m` | 1,000,000 / 50.0 MB | `rustc 1.98.1` default LLVM (`-O0`) | 114,213 ms (1m 54s) | 8.79 GiB | 185.4 MiB | 257 ms | 140.52 MiB | `0` / `1` |
| `1m` | 1,000,000 / 50.0 MB | `rustc 1.98.1` LLVM `-O3` + 256 CGUs + `mold`† | 52,071 ms (52.1s) | 6.30 GiB | 4.38 MiB | 4 ms | 1.61 MiB | `0` / `1` |
| `1m` | 1,000,000 / 50.0 MB | `rustc 1.98.1` tuned LLVM (`-O0`) + 256 CGUs + `mold` | 39,939 ms (39.9s) | 5.98 GiB | 39.7 MiB | 36 ms | 27.88 MiB | `0` / `1` |
| `1m` | 1,000,000 / 50.0 MB | `rustc nightly` Cranelift + 256 CGUs + `mold` | 31,800 ms (31.8s) | 7.89 GiB | 88.9 MiB | 59 ms | 74.74 MiB | `0` / `1` |
| `1m` | 1,000,000 / 50.0 MB | **Omega 2.1 RC (`--mode rust --stream`)** | **194 ms** (164x vs fastest Rust) | **8.50 MiB** (721x-1,058x less) | **6.83 MiB** | 18 ms | **6.77 MiB** (4x-21x less vs `-O0`/Cranelift) | `0` / `1` |
| `1b` | 1,000,000,000 / 57.44 GB | `rustc` (LLVM `-O0`/`-O3` or Cranelift) | `NOT_RUN` | `NOT_RUN` | `NOT_RUN` | `NOT_RUN` | `NOT_RUN` | Exceeds `rustc` 4 GiB `SourceMap` `BytePos(u32)` limit |
| `1b` | 1,000,000,000 / 57.44 GB | **Omega 2.1 RC (`--mode rust --stream`)** | **163,927 ms** (2m 43.9s)* | **1.58 GiB** (`1,661,508 KiB`) | **7.25 GiB** (`d0d56bac...`) | **57.5 s** | **5.43 GiB** (`5,693,300 KiB`) | `0` / `1` (+ 1M coeff `1`, syntax `61`) |

*\*The `1b` serial wall time (`163,927 ms`) includes live `zstd -dcq` decompression of the 11.80 GB archive into 57.44 GB of Rust source piped straight into `omc`. Compile Peak RSS (`1.58 GiB`) is measured on `omc` itself (3.8x less RAM than tuned `rustc` uses on 1M lines). Runtime Peak RSS (`5.43 GiB`) is demand-paged across the `7.25 GiB` native ELF.*

*†Under `rustc -O3`, because `main()` passes a compile-time constant (`73`), LLVM constant-folds and dead-code-eliminates the entire function tree across `10k`, `100k`, and `1m` into the exact same `4,595,704`-byte (`4.38 MiB`) binary (`3-4 ms`, `1.61 MiB` runtime startup RSS). Even with non-constant runtime inputs, LLVM `-O3` emits faster steady-state arithmetic than Omega's single-pass non-optimizing `--stream` backend (strength-reducing `% 65521` and inlining), at the cost of `52.1 s` and `6.30 GiB` compile RAM at `1m`.*

### 2. Cloud x86-64 1-Billion-Line Verification (`CLOUD_X86_VM`, Intel Xeon @ 2.30 GHz)

Verified on `2026-12-27` UTC with Omega 2.1.0 RC `x86linux/omc` (`d2ebb378409b...`). Raw logs: [receipts/cloud-x86linux-1b/](receipts/cloud-x86linux-1b/).

- **Input:** `1,000,000,000` lines, `57,440,915,185` bytes, SHA-256 `e1c7fc33171d1507d052ec870d6ed48657d050b323b6a6526e39f7ade4313d7d`
- **Pipeline Wall Time:** `18m 10.6s` (VM lacked `zstd` and GNU `time`; pipeline included on-the-fly generation + `wc` + `sha256sum` + `omc`)
- **Output ELF64 x86-64 Binary:** `7,785,262,304` bytes, SHA-256 `599219abf575b704e565a7302fd6f3b840956be4fdb95b7b90705861a935666e`
- **Execution Time:** `20.34 s`, exit `0`
- **Negative Controls:** 1B altered tail exited `1` (exact 3-byte diff in `diffs`), 1M altered coefficient exited `1`, 1M malformed syntax exited `61` at line `1000001` with original `program` preserved
- **Cloud x86-64 `rustc` ladder:** `NOT_RUN` from this ARM64 host (`agy 1.6.4 --remote-agent` does not yet support non-interactive `--print`). Open [BigChongus_2_Rust_vs_Omega21_Colab.ipynb](https://colab.research.google.com/github/drakestapleton/bigchongus-2/blob/main/notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb) on Google Colab to run the live x86-64 `rustc` vs Omega 2.1 ladder and 1B benchmark directly in your browser.

### 3. Cloud x86-64 same-bytes run on Intel Xeon Platinum 8573C

The [run record and offline checks](receipts/cloud-x86linux-20261227/) cover both compilers through 1m and Omega alone at 1b. The 1b build took 335.645 s including decompression. Its executable SHA-256, ten audit fields and three altered bytes match the earlier x86-64 run above.

---

## Fairness, Scope, and Architecture Transparency

We want this comparison to stand up to strict compiler-engineering scrutiny. Here is what is identical and what differs:

1. **Identical bytes, hardware, and pass/fail contract:** Every rung (`10k`, `100k`, `1m`, `1b`) feeds the exact same unmodified `workload.rs` file (SHA-256 verified before and after both builds) into `rustc` (via the 3-line pure Rust [driver.rs](driver.rs)) and Omega 2.1 (`omc --mode rust --stream`). Both produce standalone native executables that must exit `0` on the valid input and exit `1` when the final comparison constant is mutated.
2. **No sandbagging `rustc`:** We benchmarked `rustc` in three modes, including its fastest production configuration (`-C opt-level=0 -C debuginfo=0 -C overflow-checks=no -C panic=abort -C codegen-units=256 -C link-arg=-fuse-ld=mold`) and its fastest experimental compile-speed backend (`nightly` Cranelift + `256 CGUs` + `mold`), using all 20 cores. The live side-by-side videos pit Omega 2.1 against **whichever Rust setup was fastest on that rung**.
3. **Why `rustc` has no streaming mode:** `rustc` loads the entire crate into an in-memory `SourceMap` indexed by 32-bit `BytePos(u32)` offsets, imposing a hard **4 GiB (`4,294,967,295` B)** limit on a single crate's source bytes regardless of RAM. That is why `1b` (`57.44 GB`) is `NOT_RUN` for `rustc`.
4. **General-purpose compiler vs specialized streaming backend:** `rustc` compiles full Rust (macros, name resolution, type inference, trait solving, borrow checking, MIR, and LLVM/Cranelift codegen). Omega 2.1's `--mode rust --stream` is a single-pass streaming frontend for this scalar Rust subset (`u32` arithmetic, function calls, checkpoint `if`s). This benchmark measures end-to-end compilation and execution on this connected scalar Rust workload; it does not claim full Rust language coverage.
5. **What Omega 2.1 emits (audited transparently):** Every Omega 2.1 binary is checked by an independent pure-Omega binary reader ([source/layout.om](source/layout.om), [source/layout-spark.om](source/layout-spark.om), [source/layout-apple.om](source/layout-apple.om)). At 1B lines, Omega 2.1 deduplicates function bodies into **4 native machine-code templates (`10,624 B` ARM64 / `10,520 B` x86-64)** paired with **7,785,251,628 B of per-function operand and checkpoint records** in one flat ELF64 executable, executing all `910,521,512` arithmetic steps and all `17,895,697` functions at runtime (confirmed by negative controls and 20-57s of real CPU execution).

| Independent ELF Audit Metric (1B Lines) | ARM64 Spark (`a64linux`) | x86-64 Cloud VM (`x86linux`) |
| --- | ---: | ---: |
| `helper_functions` | 17,895,697 | 17,895,697 |
| `leaf_functions` | 16,777,216 | 16,777,216 |
| `arithmetic_steps` | 910,521,512 | 910,521,512 |
| `code_template_shapes` | 4 | 4 |
| `native_code_bytes` | 10,624 B | 10,520 B |
| `function_record_bytes` | 7,785,251,628 B | 7,785,251,628 B |
| `executable_total_bytes` | 7,785,262,408 B | 7,785,262,304 B |
| `compact_arithmetic_steps` | 910,521,512 (100%) | 910,521,512 (100%) |

---

## How the Same-Bytes Swap Works

```rust
// driver.rs (3-line pure Rust entry wrapper; workload.rs stays 100% untouched)
mod workload;

fn main() -> std::process::ExitCode {
    std::process::ExitCode::from(workload::main())
}
```

```bash
# Side A: tuned rustc compiles workload.rs (SHA-256 verified before and after)
rustc -C opt-level=0 -C debuginfo=0 -C overflow-checks=no -C panic=abort \
      -C codegen-units=256 -C link-arg=-fuse-ld=mold driver.rs -o prog_rustc && ./prog_rustc

# Side B: swap rustc for Omega 2.1 on the EXACT SAME workload.rs bytes
./omc --mode rust --stream --target a64linux --out prog_omega < workload.rs && ./prog_omega
```

## Reproduce Locally (Linux x86-64 / ARM64 or macOS ARM64)

Prerequisites: POSIX `sh` / `bash`, `sha256sum` (or `shasum`), and optionally `rustc` (for side-by-side comparison), GNU or BSD `/usr/bin/time` (optional; if absent, wall time uses the shell timer and peak RSS is reported as `NOT_MEASURED`), and `zstd` / `curl` (only needed for the optional 1B rung or `--source hf`).

```bash
# Cold-bootstrap Omega 2.1 from source and run the 10k / 100k / 1m ladder 100% offline
./scripts/bench.sh ladder

# Run an unseen auditor-seeded workload (any seed and line count >= 9)
./scripts/bench.sh --independent --seed 987654 --lines 25000

# Run the full 1-billion-line Omega 2.1 benchmark (generates locally by default, or pass --source hf to download 11.80 GB 1b.rs.zst; allow >= 35 GB free disk)
./scripts/bench.sh 1b --source hf

# Verify generated or downloaded dataset files independently
./scripts/verify_dataset.sh data/
```

To record your own live side-by-side videos (requires `Xvfb`, `tmux`, `gnome-terminal`, `inotifywait`, `ffmpeg`):

```bash
./scripts/record_side_by_side.sh 100k data/100k.rs tools/BigChongus-2.1/a64linux out-100k.mp4 llvm-tuned
./scripts/record_1b_bitstream.sh data/1b.rs.zst tools/BigChongus-2.1/a64linux out-1b.mp4
```

## Reproduce in Google Colab (Free x86-64 CPU Runtime)

1. Open [BigChongus_2_Rust_vs_Omega21_Colab.ipynb](https://colab.research.google.com/github/drakestapleton/bigchongus-2/blob/main/notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb) in Google Colab (standard CPU runtime, no GPU needed).
2. Run **Cell 1** to verify `x86_64`, install `zstd`/`time`/`rustc`, and download + SHA-256 verify the pinned Omega 2.1.0 RC kit from Hugging Face.
3. Run **Cell 2** for the live side-by-side `rustc` vs Omega 2.1 ladder (`10k`, `100k`, `1m`).
4. Run **Cell 3** for the live 1-billion-line (`57.44 GB`) Omega 2.1 benchmark, labeled 10-line ELF audit, `program.sha256`, peak RSS, execution time, and all negative controls.
5. Run **Cell 4** to download `bigchongus2-colab-results.tar.gz`.

## License and Attribution

MIT License. See [LICENSE](LICENSE), [NOTICE](NOTICE), and [TrillionLines.NOTICE](TrillionLines.NOTICE).
