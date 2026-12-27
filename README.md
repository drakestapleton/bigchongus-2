# BigChongus 2: Same-Bytes Rust Compiler Comparison (`rustc` vs Omega 2.1)

Compile the **exact same Rust file byte for byte** with `rustc` (including Rust's fastest LLVM + `mold` + 256 codegen units and nightly Cranelift + `mold` setups), then swap out `rustc` for **Omega 2.1** (`omc --mode rust --stream`) on the identical bytes and compare compile time, peak RAM, binary size, execution time, and verification side by side.

- **Public Dataset (10K to 1B lines, 11.80 GB `1b.rs.zst`, pinned Omega 2.1 RC kit):** https://huggingface.co/datasets/drakestapleton/bigchongus-billion-lines
- **Google Colab Notebook (x86-64):** [Open in Google Colab](https://colab.research.google.com/github/drakestapleton/bigchongus-2/blob/main/notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb) ([source .ipynb](notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb))
- **CLI Benchmark Runner (Linux ARM64 / x86-64 / macOS ARM64):** [scripts/bench.sh](scripts/bench.sh)

---

## Live Side-by-Side Terminal Recordings

### 100,000 Lines (5.38 MB Rust): Omega 2.1 vs Fastest Tuned `rustc 1.98.1` (`LLVM + 256 CGUs + mold`)

![BigChongus 2 100K live side-by-side: Omega 2.1 vs tuned rustc LLVM + mold](videos/hero-100k.gif)

### 1,000,000,000 Lines (57.44 GB Rust): Live Real-Time ELF Bitstream (Left) & Live Rust Source Stream (Right)

![BigChongus 2 1B live real-time ELF bitstream and Rust source stream](videos/hero-1b-bitstream.gif)

### Full-Resolution 1920x840 30fps Recordings (Each Rung)

All split-screen recordings are captured live at 1x real time (`Xvfb` + `tmux` + `ffmpeg x11grab`, synchronized start via `inotifywait`, byte-identical `workload.rs` SHA-256 on both panes). Official benchmark rankings below come from clean serial runs.

| Rung | Lines / Source | Left Pane (Omega 2.1) | Right Pane (Fastest Rust Setup) | Full 1920x840 30fps Video |
| --- | --- | --- | --- | --- |
| `10k` | 10,000 lines (561 KB) | `omc --mode rust --stream` | `rustc 1.98.1` LLVM + 256 CGUs + `mold` | [videos/bigchongus2-10k-omega-vs-rustc.mp4](videos/bigchongus2-10k-omega-vs-rustc.mp4) (163 KB) |
| `100k` | 100,000 lines (5.38 MB) | `omc --mode rust --stream` | `rustc 1.98.1` LLVM + 256 CGUs + `mold` | [videos/bigchongus2-100k-omega-vs-rustc.mp4](videos/bigchongus2-100k-omega-vs-rustc.mp4) (347 KB) |
| `1m` | 1,000,000 lines (50.0 MB) | `omc --mode rust --stream` | `rustc 1.100.0-nightly` Cranelift + 256 CGUs + `mold` | [videos/bigchongus2-1m-omega-vs-rustc.mp4](videos/bigchongus2-1m-omega-vs-rustc.mp4) (1.3 MB) |
| `1b` | 1,000,000,000 lines (57.44 GB) | Live 7.78 GB ELF bitstream + execution | Live Rust input stream + `rustc` 4 GiB `BytePos` ceiling | Reproduce locally (`~5 min` on Spark): `./scripts/record_1b_bitstream.sh data/1b.rs.zst tools/BigChongus-2.1/a64linux 1b.mp4` |
| `250k (Blood)` | 250,000 lines (14.38 MB Blood) | `omc --mode rust --stream` | `blood 0.0.23` (`blood build main -o app`) | [videos/bigchongus2-250k-blood-vs-omega.mp4](videos/bigchongus2-250k-blood-vs-omega.mp4) (133 KB) |

---

## Blood vs. Omega (250,000 Lines, Spark ARM64)

Compile the **exact same 250,000-line Blood source file byte for byte** ([blood-vs-omega/250k-compile-race/main.blood](blood-vs-omega/250k-compile-race/main.blood), `14,375,089` bytes, SHA-256 `f5de1a0d1c91a66e...`) with `blood 0.0.23` and Omega 2.1 (`omc --mode rust --stream`), run both native executables to confirm exit `0`, and verify the changed-answer negative control exits `1`.

- **Split-screen recording (1x real time, CPUs 16-19):** [videos/bigchongus2-250k-blood-vs-omega.mp4](videos/bigchongus2-250k-blood-vs-omega.mp4) ([preview.svg](blood-vs-omega/250k-compile-race/preview.svg))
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

*Apple Silicon M2 full-compiler challenge (`blood-vs-omega/omega-blood-m2/`): Verified physical Apple M2 `blood_cpp` baseline (`baseline.json`, `UPSTREAM_SHA256.txt`, `upstream_gguf/`), optimized Metal compute kernels (`kernels/`), and pure-Omega 1080p60 video renderer (`render/`) are staged under [blood-vs-omega/omega-blood-m2/](blood-vs-omega/omega-blood-m2/). Final head-to-head M2 qualification receipts and video will be added once end-to-end qualification completes.*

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

Prerequisites: `bash`, `curl`, `sha256sum` (or `shasum`), `zstd`, GNU `/usr/bin/time` (or macOS `/usr/bin/time`), and `rustc`.

```bash
# Run the 10k / 100k / 1m side-by-side rustc vs Omega 2.1 ladder (auto-downloads pinned dataset & 2.1 RC kit from Hugging Face)
./scripts/bench.sh ladder

# Run the full 1-billion-line Omega 2.1 benchmark (downloads 11.80 GB 1b.rs.zst from Hugging Face; allow >= 35 GB free disk)
./scripts/bench.sh 1b

# Verify downloaded dataset files independently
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
