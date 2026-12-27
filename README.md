# BigChongus 2: Same-Bytes Rust Compiler Comparison (`rustc` vs Omega 2.1)

Compile the **exact same Rust file byte for byte** with `rustc`, then swap out `rustc` for **Omega 2.1** (`omc --mode rust --stream`) on the identical bytes and compare compile time, peak RAM, binary size, execution time, and verification side by side.

This is our second compiler comparison. Every workload from 10,000 lines up to 1,000,000,000 lines (`57.44 GB` uncompressed Rust source) is publicly hosted on Hugging Face with pinned SHA-256 digests:

- **Public Dataset (Hugging Face):** https://huggingface.co/datasets/drakestapleton/bigchongus-billion-lines
- **Google Colab Notebook (x86-64):** [Open in Google Colab](https://colab.research.google.com/github/drakestapleton/bigchongus-2/blob/main/notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb) ([source .ipynb](notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb))
- **CLI Benchmark Runner (Linux ARM64 / x86-64 / macOS ARM64):** [scripts/bench.sh](scripts/bench.sh)

## Headline Results (Verified on 2026-12-27 UTC)

### 1. Head-to-Head on Spark ARM64 (`PHYSICAL`, `Linux aarch64`, 20-core Grace Cortex-X925/A725, 128 GiB RAM)

Same unmodified Rust file (`workload.rs`, SHA-256 checked before and after both compilers). `rustc 1.98.1` compiles at `-C opt-level=0` (its fastest debug profile) using the 3-line pure Rust [driver.rs](driver.rs). Omega 2.1.0 RC (`omc` SHA-256 `2992a191...`) compiles the exact same `workload.rs` via `omc --mode rust --stream --target a64linux`. Full raw logs: [receipts/spark-a64linux/summary.tsv](receipts/spark-a64linux/summary.tsv).

| Rung | Lines | Source Bytes | Compiler | Compile Wall | Peak RSS | Binary Size | Exec Time | Exit / Neg Exit |
| --- | ---: | ---: | --- | ---: | ---: | ---: | ---: | --- |
| `10k` | 10,000 | 560,817 B | `rustc 1.98.1` | 2,057 ms | 226.7 MiB | 6.60 MiB | 6 ms | `0` / `1` |
| `10k` | 10,000 | 560,817 B | **Omega 2.1 RC** | **10 ms** (206x faster) | **1.0 MiB** (226x less) | **82 KiB** | 8 ms | `0` / `1` |
| `100k` | 100,000 | 5,375,089 B | `rustc 1.98.1` | 15,109 ms | 1.14 GiB | 24.8 MiB | 35 ms | `0` / `1` |
| `100k` | 100,000 | 5,375,089 B | **Omega 2.1 RC** | **28 ms** (540x faster) | **2.6 MiB** (455x less) | **735 KiB** | 4 ms | `0` / `1` |
| `1m` | 1,000,000 | 50,003,441 B | `rustc 1.98.1` | 114,213 ms (1m 54s) | 8.79 GiB | 185.4 MiB | 257 ms | `0` / `1` |
| `1m` | 1,000,000 | 50,003,441 B | **Omega 2.1 RC** | **194 ms** (589x faster) | **8.5 MiB** (1,058x less) | **6.83 MiB** | 18 ms | `0` / `1` |
| `1b` | 1,000,000,000 | 57,440,915,185 B | `rustc 1.98.1` | `NOT_RUN` | `NOT_RUN` | `NOT_RUN` | `NOT_RUN` | Exceeds whole-crate RAM/time ceiling |
| `1b` | 1,000,000,000 | 57,440,915,185 B | **Omega 2.1 RC** | **163,927 ms** (2m 43.9s)* | **1.58 GiB** | **7.25 GiB** | **57.5 s** | `0` / `1` (1B tail, 1M coeff, 1M syntax=61) |

*\*The `1b` wall time (`163,927 ms`) includes live `zstd -dcq` decompression of the 11.80 GB compressed archive into 57.44 GB of Rust source piped straight into `omc`. Peak RSS (`1,661,508 KiB` = `1.58 GiB`) is measured on the `omc` process itself: 5.5x less RAM to compile 1,000x more code than `rustc` used on `1m`.*

### 2. Cloud x86-64 1-Billion-Line Verification (`CLOUD_X86_VM`, Intel Xeon @ 2.30 GHz)

Verified on `2026-12-27` UTC with Omega 2.1.0 RC `x86linux/omc` (`d2ebb378409b...`). Raw logs: [receipts/cloud-x86linux-1b/](receipts/cloud-x86linux-1b/).

- **Input:** `1,000,000,000` lines, `57,440,915,185` bytes, SHA-256 `e1c7fc33171d1507d052ec870d6ed48657d050b323b6a6526e39f7ade4313d7d`
- **Pipeline Wall Time:** `18m 10.6s` (VM lacked `zstd` and GNU `time`; pipeline included on-the-fly generation + `wc` + `sha256sum` + `omc`)
- **Output ELF64 x86-64 Binary:** `7,785,262,304` bytes, SHA-256 `599219abf575b704e565a7302fd6f3b840956be4fdb95b7b90705861a935666e`
- **Execution Time:** `20.34 s`, exit `0`
- **Negative Controls:** 1B altered tail exited `1` (exact 3-byte diff in `diffs`), 1M altered coefficient exited `1`, 1M malformed syntax exited `61` at line `1000001` with original `program` preserved
- **Cloud x86-64 `rustc` ladder:** `NOT_RUN` from this ARM64 host (`agy 1.6.4 --remote-agent` does not yet support non-interactive `--print`). Open [notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb](notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb) on Google Colab to run the live x86-64 `rustc` vs Omega 2.1 ladder and 1B benchmark directly in your browser.

## How the Same-Bytes Swap Works

Every workload file (`workload.rs`) is pure scalar Rust generated in postorder by [source/stream.om](source/stream.om):
- Leaf functions execute deterministic `u32` arithmetic chains (`((v * a + b) ^ c) % 65521`).
- Internal nodes call 16 child functions in sequence and check every intermediate return value against its expected checkpoint.
- `pub fn main() -> u8` checks the final root answer and returns `0` on match or `1` on mismatch.

Because `workload.rs` exports `pub fn main() -> u8`, **Side A (`rustc`)** compiles it with zero edits through the 3-line pure Rust [driver.rs](driver.rs):

```rust
mod workload;

fn main() -> std::process::ExitCode {
    std::process::ExitCode::from(workload::main())
}
```

```bash
# Side A: rustc compiles workload.rs (SHA-256 verified before and after)
rustc -C opt-level=0 driver.rs -o prog_rustc && ./prog_rustc

# Side B: swap rustc for Omega 2.1 on the EXACT SAME workload.rs bytes
./omc --mode rust --stream --target a64linux --out prog_omega < workload.rs && ./prog_omega
```

## Architecture Transparency (What Omega 2.1 Emits)

Every Omega 2.1 binary is audited by an independent pure-Omega binary reader ([source/layout.om](source/layout.om) for x86-64 Linux, [source/layout-spark.om](source/layout-spark.om) for ARM64 Linux, [source/layout-apple.om](source/layout-apple.om) for Apple Silicon macOS). At 1,000,000,000 lines, the audited structure is:

| Audit Metric | Value (ARM64 Spark) | Value (x86-64 Cloud VM) |
| --- | ---: | ---: |
| `helper_functions` | 17,895,697 | 17,895,697 |
| `leaf_functions` | 16,777,216 | 16,777,216 |
| `arithmetic_steps` | 910,521,512 | 910,521,512 |
| `code_template_shapes` | 4 | 4 |
| `native_code_bytes` | 10,624 B | 10,520 B |
| `function_record_bytes` | 7,785,251,628 B | 7,785,251,628 B |
| `executable_total_bytes` | 7,785,262,408 B | 7,785,262,304 B |
| `compact_arithmetic_steps` | 910,521,512 (100%) | 910,521,512 (100%) |

Omega 2.1's streaming Rust frontend compiles the 17.9M functions into **4 deduplicated native machine-code templates (~10.5 KB)** paired with **7.78 GB of per-function operand and checkpoint records** inside one native ELF64 executable. Every arithmetic step and every checkpoint is parsed from the Rust source stream, encoded into the binary, audited, and executed at runtime (as proven by flipping a single coefficient or comparison constant and observing exit `1`).

This comparison measures complete end-to-end build and run paths on this specific connected scalar Rust workload. `rustc` is a general-purpose whole-crate compiler with borrow checking, trait resolution, full language coverage, and LLVM code generation; Omega 2.1's `--mode rust --stream` is a specialized streaming scalar Rust compiler mode designed for linear-time, low-memory compilation of massive files.

## Reproduce Locally (Linux x86-64 / ARM64 or macOS ARM64)

Prerequisites: `bash`, `curl`, `sha256sum` (or `shasum`), `zstd`, GNU `/usr/bin/time` (or macOS `/usr/bin/time`), and `rustc`.

```bash
# Run the 10k / 100k / 1m side-by-side rustc vs Omega 2.1 ladder (auto-downloads pinned dataset & 2.1 RC kit from Hugging Face)
./scripts/bench.sh ladder

# Run the full 1-billion-line Omega 2.1 benchmark (downloads 11.80 GB 1b.rs.zst from Hugging Face; allow >= 35 GB free disk)
./scripts/bench.sh 1b

# Or generate workloads locally instead of downloading from Hugging Face (byte-identical SHA-256 verified)
./scripts/bench.sh --source gen ladder
```

To verify downloaded dataset files independently:

```bash
./scripts/verify_dataset.sh data/
# Add VERIFY_DECOMPRESSED=1 to also hash the full 57.44 GB decompressed 1b.rs.zst stream
VERIFY_DECOMPRESSED=1 ./scripts/verify_dataset.sh data/
```

## Reproduce in Google Colab (Free x86-64 CPU Runtime)

1. Open [notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb](notebooks/BigChongus_2_Rust_vs_Omega21_Colab.ipynb) in Google Colab (standard CPU runtime, no GPU needed).
2. Run **Cell 1** to verify `x86_64`, install `zstd`/`time`/`rustc`, and download + SHA-256 verify the pinned Omega 2.1.0 RC kit from Hugging Face.
3. Run **Cell 2** for the live side-by-side `rustc` vs Omega 2.1 ladder (`10k`, `100k`, `1m`).
4. Run **Cell 3** for the live 1-billion-line (`57.44 GB`) Omega 2.1 benchmark, labeled 10-line ELF audit, `program.sha256`, peak RSS, execution time, and all negative controls.
5. Run **Cell 4** to download `bigchongus2-colab-results.tar.gz`.

## License and Attribution

MIT License. See [LICENSE](LICENSE), [NOTICE](NOTICE), and [TrillionLines.NOTICE](TrillionLines.NOTICE).
