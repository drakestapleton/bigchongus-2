#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# BigChongus 2: Side-by-side rustc vs Omega 2.1 benchmark runner.
# Compiles the exact same Rust file (byte-for-byte verified before and after
# each compiler) with rustc (-C opt-level=0) and Omega 2.1 (omc --mode rust --stream).
set -euo pipefail
export LC_ALL=C TZ=UTC

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HF_BASE="${BIGCHONGUS_HF_BASE:-https://huggingface.co/datasets/drakestapleton/bigchongus-billion-lines/resolve/main}"
KIT_DIR="${BIGCHONGUS_KIT_DIR:-$ROOT/tools/BigChongus-2.1}"
DATA_DIR="${BIGCHONGUS_DATA_DIR:-$ROOT/data}"
OUT_BASE="${BIGCHONGUS_OUT_DIR:-$ROOT/results}"
RUSTC_TIMEOUT="${RUSTC_TIMEOUT:-600}"
MODES=()
FETCH_MODE="auto"   # auto | hf | generate
SKIP_RUSTC=0

usage() {
  cat <<'EOF'
Usage: scripts/bench.sh [options] [rungs...]

Rungs: 10k, 100k, 1m, 1b, ladder (default: 10k 100k 1m)
Options:
  --kit-dir DIR          Path to extracted BigChongus-2.1 kit
  --data-dir DIR         Path to cached .rs / .rs.zst files
  --out-dir DIR          Directory for run output receipts
  --rustc-timeout SEC    Timeout per rustc invocation (default: 600)
  --source auto|hf|gen   Obtain workloads via Hugging Face or local generate
  --skip-rustc           Run Omega 2.1 only (useful for 1b-only checks)
  -h, --help             Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --kit-dir) KIT_DIR="$2"; shift 2 ;;
    --data-dir) DATA_DIR="$2"; shift 2 ;;
    --out-dir) OUT_BASE="$2"; shift 2 ;;
    --rustc-timeout) RUSTC_TIMEOUT="$2"; shift 2 ;;
    --source) FETCH_MODE="$2"; shift 2 ;;
    --skip-rustc) SKIP_RUSTC=1; shift ;;
    -h|--help) usage; exit 0 ;;
    ladder) MODES+=(10k 100k 1m); shift ;;
    10k|100k|1m|1b) MODES+=("$1"); shift ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done
if [[ ${#MODES[@]} -eq 0 ]]; then
  MODES=(10k 100k 1m)
fi

detect_target() {
  local os arch
  os="$(uname -s)"
  arch="$(uname -m)"
  if [[ "$os" == "Linux" && "$arch" == "aarch64" ]]; then
    echo "a64linux"
  elif [[ "$os" == "Linux" && "$arch" == "x86_64" ]]; then
    echo "x86linux"
  elif [[ "$os" == "Darwin" && "$arch" == "arm64" ]]; then
    echo "a64macos"
  else
    echo "Unsupported host: $os $arch (expected Linux x86_64/aarch64 or macOS arm64)" >&2
    exit 2
  fi
}

hash_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

hash_stdin() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | awk '{print $1}'
  else
    shasum -a 256 | awk '{print $1}'
  fi
}

file_bytes() {
  if stat -c '%s' "$1" >/dev/null 2>&1; then
    stat -c '%s' "$1"
  else
    stat -f '%z' "$1"
  fi
}

now_ns() {
  date +%s%N 2>/dev/null || echo 0
}

parse_time_field() {
  local file="$1" key="$2"
  awk -F': ' -v k="$key" '$1 ~ k {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}' "$file"
}

print_labeled_audit() {
  local audit_file="$1"
  local labels=(
    "helper_functions"
    "leaf_functions"
    "arithmetic_steps"
    "code_template_shapes"
    "native_code_bytes"
    "function_record_bytes"
    "executable_total_bytes"
    "unpacked_literal_bytes"
    "packed_operand_bytes"
    "compact_arithmetic_steps"
  )
  local i=0 val
  while IFS= read -r val; do
    if [[ $i -lt ${#labels[@]} ]]; then
      printf "  %-26s %s\n" "${labels[$i]}:" "$val"
    else
      printf "  field_%-20d %s\n" "$i" "$val"
    fi
    i=$((i + 1))
  done < "$audit_file"
}

TARGET="$(detect_target)"
TIME_FLAG="-v"
if [[ "$TARGET" == "a64macos" ]]; then
  TIME_BIN="/usr/bin/time"
  TIME_FLAG="-l"
else
  TIME_BIN="/usr/bin/time"
  [[ -x "$TIME_BIN" ]] || { echo "GNU time (/usr/bin/time) is required." >&2; exit 2; }
fi

parse_rss_kb() {
  local file="$1"
  if [[ "$TARGET" == "a64macos" ]]; then
    awk '/maximum resident set size/ {printf "%d", $1/1024; exit}' "$file"
  else
    awk -F': ' '/Maximum resident set size/ {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}' "$file"
  fi
}

run_with_timeout() {
  local secs="$1"; shift
  if command -v timeout >/dev/null 2>&1; then
    timeout --kill-after=10s "$secs" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then
    gtimeout --kill-after=10s "$secs" "$@"
  else
    "$@"
  fi
}

ensure_kit() {
  if [[ -x "$KIT_DIR/$TARGET/omc" && -x "$KIT_DIR/$TARGET/generate" && -x "$KIT_DIR/$TARGET/verify" ]]; then
    return 0
  fi
  mkdir -p "$(dirname "$KIT_DIR")"
  local tgz="$(dirname "$KIT_DIR")/BigChongus-2.1-native.tar.gz"
  local expected_sha
  expected_sha="$(awk '{print $1}' "$ROOT/expected/BigChongus-2.1-native.tar.gz.sha256" 2>/dev/null || true)"
  if [[ ! -f "$tgz" ]]; then
    echo "Downloading pinned Omega 2.1.0 RC kit from Hugging Face..."
    curl -fSL "$HF_BASE/tools/BigChongus-2.1-native.tar.gz" -o "$tgz"
  fi
  if [[ -n "$expected_sha" ]]; then
    local actual_sha
    actual_sha="$(hash_file "$tgz")"
    if [[ "$actual_sha" != "$expected_sha" ]]; then
      echo "Kit SHA-256 mismatch: expected $expected_sha got $actual_sha" >&2
      exit 3
    fi
  fi
  tar -xzf "$tgz" -C "$(dirname "$KIT_DIR")"
  (cd "$KIT_DIR" && sha256sum -c SHA256SUMS.txt >/dev/null 2>&1 || shasum -a 256 -c SHA256SUMS.txt >/dev/null)
}

ensure_kit

OMC="$KIT_DIR/$TARGET/omc"
GEN="$KIT_DIR/$TARGET/generate"
VER="$KIT_DIR/$TARGET/verify"
OMC_SHA="$(hash_file "$OMC")"

RUSTC_BIN=""
RUSTC_VER="unavailable"
RUSTC_SHA="none"
if [[ "$SKIP_RUSTC" -eq 0 ]]; then
  export PATH="$HOME/.cargo/bin:$PATH"
  if command -v rustc >/dev/null 2>&1; then
    RUSTC_BIN="$(command -v rustc)"
    if command -v rustup >/dev/null 2>&1; then
      RUSTC_BIN="$(rustup which rustc 2>/dev/null || echo "$RUSTC_BIN")"
    fi
    RUSTC_VER="$("$RUSTC_BIN" --version)"
    RUSTC_SHA="$(hash_file "$RUSTC_BIN")"
  else
    echo "Warning: rustc not found on PATH; rustc trials will be recorded as NOT_RUN." >&2
  fi
fi

mkdir -p "$DATA_DIR" "$OUT_BASE"
RUN_STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
RUN_DIR="$(mktemp -d "$OUT_BASE/run-${TARGET}-${RUN_STAMP}-XXXXXX")"
SUMMARY_TSV="$RUN_DIR/summary.tsv"
META_TXT="$RUN_DIR/environment.txt"

{
  echo "started_utc=$(date -u +%FT%TZ)"
  echo "target=$TARGET"
  echo "uname=$(uname -smr)"
  echo "cpu=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^[ \t]*//' || true)"
  echo "lscpu_model=$(lscpu 2>/dev/null | awk -F: '/Model name:/ {gsub(/^[ \t]+/, "", $2); print $2}' | paste -sd ',' - || sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)"
  echo "cpus=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo unknown)"
  echo "mem_kb=$(awk '/MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || sysctl -n hw.memsize 2>/dev/null || echo unknown)"
  echo "omc_binary=$(basename "$OMC") ($TARGET)"
  echo "omc_sha256=$OMC_SHA"
  echo "rustc_version=$RUSTC_VER"
  echo "rustc_sha256=$RUSTC_SHA"
  echo "rustc_timeout_sec=$RUSTC_TIMEOUT"
  echo "driver_sha256=$(hash_file "$ROOT/driver.rs")"
} | tee "$META_TXT"

printf "rung\tlines\tsource_bytes\tsource_sha256\tcompiler\tstatus\tcompile_wall_ms\tcompile_rss_kb\tbinary_bytes\tbinary_sha256\texec_wall_ms\texec_rss_kb\texec_exit\tneg_exit\tnotes\n" > "$SUMMARY_TSV"

prepare_rung_raw() {
  local rung="$1" rows="$2" dest="$DATA_DIR/${rung}.rs"
  local exp_sha exp_rows exp_bytes
  exp_sha="$(awk '{print $1}' "$ROOT/expected/${rung}.sha256")"
  read -r exp_rows exp_bytes < "$ROOT/expected/${rung}.count"

  if [[ -f "$dest" ]]; then
    if [[ "$(hash_file "$dest")" != "$exp_sha" ]]; then
      echo "Cached $dest failed SHA-256 check; removing." >&2
      rm -f "$dest"
    fi
  fi
  if [[ ! -f "$dest" ]]; then
    if [[ "$FETCH_MODE" == "hf" || "$FETCH_MODE" == "auto" ]]; then
      if curl -fsSL "$HF_BASE/data/${rung}.rs" -o "$dest.tmp" 2>/dev/null; then
        mv -f "$dest.tmp" "$dest"
      else
        rm -f "$dest.tmp"
        if [[ "$FETCH_MODE" == "hf" ]]; then
          echo "Failed to download ${rung}.rs from $HF_BASE" >&2
          exit 4
        fi
        "$GEN" "$rows" > "$dest"
      fi
    else
      "$GEN" "$rows" > "$dest"
    fi
  fi
  local got_sha got_rows got_bytes
  got_sha="$(hash_file "$dest")"
  read -r got_rows got_bytes < <(wc -lc < "$dest")
  if [[ "$got_sha" != "$exp_sha" || "$got_rows" != "$exp_rows" || "$got_bytes" != "$exp_bytes" ]]; then
    echo "Verification failed for $dest (sha=$got_sha expected=$exp_sha)" >&2
    exit 5
  fi
}

prepare_1b_zst() {
  local dest="$DATA_DIR/1b.rs.zst"
  local exp_zst_sha exp_src_sha
  exp_zst_sha="$(awk '{print $1}' "$ROOT/expected/1b.rs.zst.sha256" 2>/dev/null || true)"
  exp_src_sha="$(awk '{print $1}' "$ROOT/expected/source.sha256")"
  if [[ ! -f "$dest" ]]; then
    if [[ "$FETCH_MODE" == "hf" || "$FETCH_MODE" == "auto" ]]; then
      echo "Attempting to download 1b.rs.zst (11.80 GB) from Hugging Face..."
      if curl -fSL "$HF_BASE/data/1b.rs.zst" -o "$dest.tmp"; then
        mv -f "$dest.tmp" "$dest"
      else
        rm -f "$dest.tmp"
        if [[ "$FETCH_MODE" == "hf" ]]; then
          echo "Failed to download 1b.rs.zst from $HF_BASE" >&2
          exit 4
        fi
      fi
    fi
    if [[ ! -f "$dest" ]]; then
      echo "Generating 1,000,000,000 lines locally and compressing with zstd -1..."
      "$GEN" 1000000000 | zstd -q -1 --single-thread -o "$dest.tmp"
      mv -f "$dest.tmp" "$dest"
    fi
  fi
  if [[ -n "$exp_zst_sha" && "$(hash_file "$dest")" == "$exp_zst_sha" ]]; then
    echo "Verified compressed 1b.rs.zst SHA-256: $exp_zst_sha"
  else
    echo "Verifying decompressed 1b.rs.zst stream SHA-256..."
    local got_src_sha
    got_src_sha="$(zstd -dcq < "$dest" | hash_stdin)"
    if [[ "$got_src_sha" != "$exp_src_sha" ]]; then
      echo "Decompressed 1b.rs.zst SHA-256 mismatch: got $got_src_sha expected $exp_src_sha" >&2
      exit 5
    fi
  fi
}

run_raw_rung() {
  local rung="$1" rows="$2"
  prepare_rung_raw "$rung" "$rows"
  local src="$DATA_DIR/${rung}.rs"
  local src_sha src_bytes
  src_sha="$(hash_file "$src")"
  src_bytes="$(file_bytes "$src")"

  local work="$RUN_DIR/$rung"
  mkdir -p "$work"
  cp "$ROOT/driver.rs" "$work/driver.rs"
  ln -sf "$src" "$work/workload.rs"

  echo "================================================================"
  echo "RUNG: $rung ($rows lines, $src_bytes bytes, sha256=$src_sha)"
  echo "================================================================"

  # --- 1. Prepare byte-exact altered-tail negative control ---
  { head -c -128 "$src"; cat "$ROOT/expected/${rung}-negative.txt"; } > "$work/workload_neg.rs"
  local exp_bad_sha got_bad_sha
  exp_bad_sha="$(awk '{print $1}' "$ROOT/expected/${rung}-bad.sha256")"
  got_bad_sha="$(hash_file "$work/workload_neg.rs")"
  if [[ "$got_bad_sha" != "$exp_bad_sha" ]]; then
    echo "Negative control hash mismatch on $rung: got $got_bad_sha expected $exp_bad_sha" >&2
    exit 5
  fi

  # --- 2. Side A: rustc (-C opt-level=0) ---
  if [[ "$SKIP_RUSTC" -eq 0 && -n "$RUSTC_BIN" ]]; then
    [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || exit 5
    local t0 t1 wall_ms rc rss bin_bytes bin_sha ex0 ex1 ex_ms ex_rss ex_rc neg_rc status notes
    t0="$(now_ns)"
    rc=0
    run_with_timeout "$RUSTC_TIMEOUT" "$TIME_BIN" "$TIME_FLAG" -o "$work/rustc.time" \
      "$RUSTC_BIN" -C opt-level=0 "$work/driver.rs" -o "$work/prog_rustc" \
      >"$work/rustc.out" 2>"$work/rustc.err" || rc=$?
    t1="$(now_ns)"
    wall_ms=$(( (t1 - t0) / 1000000 ))
    [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || { echo "Input mutated during rustc!" >&2; exit 5; }
    rss="$(parse_rss_kb "$work/rustc.time" 2>/dev/null || echo NA)"
    if [[ "$rc" -eq 0 ]]; then
      bin_bytes="$(file_bytes "$work/prog_rustc")"
      bin_sha="$(hash_file "$work/prog_rustc")"
      ex0="$(now_ns)"; ex_rc=0
      "$TIME_BIN" "$TIME_FLAG" -o "$work/rustc-exec.time" "$work/prog_rustc" >"$work/rustc-exec.out" 2>"$work/rustc-exec.err" || ex_rc=$?
      ex1="$(now_ns)"
      ex_ms=$(( (ex1 - ex0) / 1000000 ))
      ex_rss="$(parse_rss_kb "$work/rustc-exec.time" 2>/dev/null || echo NA)"
      if [[ "$ex_rc" -ne 0 ]]; then
        status="FAIL_EXEC"
        neg_rc="NOT_RUN"
        notes="rustc compiled but executable exited $ex_rc"
      else
        # Run negative control through rustc (only if positive compile took < 120s so we don't double a 9-minute compile)
        if [[ "$wall_ms" -le 120000 ]]; then
          mkdir -p "$work/neg_rustc"
          cp "$ROOT/driver.rs" "$work/neg_rustc/driver.rs"
          cp "$work/workload_neg.rs" "$work/neg_rustc/workload.rs"
          neg_rc=0
          run_with_timeout "$RUSTC_TIMEOUT" "$RUSTC_BIN" -C opt-level=0 "$work/neg_rustc/driver.rs" -o "$work/neg_rustc/prog_neg" \
            >"$work/rustc-neg.out" 2>"$work/rustc-neg.err" || neg_rc=$?
          if [[ "$neg_rc" -eq 0 ]]; then
            neg_rc=0
            "$work/neg_rustc/prog_neg" || neg_rc=$?
          fi
          rm -rf "$work/neg_rustc"
          if [[ "$neg_rc" -eq 1 ]]; then
            status="PASS"
            notes="rustc -C opt-level=0 + 3-line driver.rs; neg control exited 1"
          else
            status="FAIL_NEG"
            notes="rustc negative control exited $neg_rc (expected 1)"
          fi
        else
          status="PASS"
          neg_rc="SKIPPED_SLOW"
          notes="rustc -C opt-level=0 passed positive compile+run; neg compile skipped (positive >120s)"
        fi
      fi
    elif [[ "$rc" -eq 124 || "$rc" -eq 137 ]]; then
      status="TIMEOUT"
      bin_bytes="NA"; bin_sha="NA"; ex_ms="NA"; ex_rss="NA"; ex_rc="NA"; neg_rc="NA"
      notes="rustc hit ${RUSTC_TIMEOUT}s timeout (rc=$rc)"
    else
      status="FAIL"
      bin_bytes="NA"; bin_sha="NA"; ex_ms="NA"; ex_rss="NA"; ex_rc="NA"; neg_rc="NA"
      notes="rustc failed (rc=$rc)"
    fi
    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
      "$rung" "$rows" "$src_bytes" "$src_sha" "rustc" "$status" "$wall_ms" "${rss:-NA}" \
      "$bin_bytes" "$bin_sha" "$ex_ms" "${ex_rss:-NA}" "$ex_rc" "$neg_rc" "$notes" >> "$SUMMARY_TSV"
    echo "[rustc]     status=$status wall_ms=$wall_ms compile_rss_kb=${rss:-NA} bin_bytes=$bin_bytes exec_ms=$ex_ms exec_rss_kb=${ex_rss:-NA} exec_rc=$ex_rc neg_rc=$neg_rc"
    rm -f "$work/prog_rustc"
  else
    printf "%s\t%s\t%s\t%s\t%s\t%s\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\t%s\n" \
      "$rung" "$rows" "$src_bytes" "$src_sha" "rustc" "NOT_RUN" "skipped or rustc unavailable" >> "$SUMMARY_TSV"
  fi

  # --- 3. Side B: Omega 2.1 (omc --mode rust --stream) on exact same bytes ---
  [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || exit 5
  local ot0 ot1 owall_ms orc orss obin_bytes obin_sha oex0 oex1 oex_ms oex_rss oex_rc oneg_rc ostatus onotes
  ot0="$(now_ns)"
  orc=0
  "$TIME_BIN" "$TIME_FLAG" -o "$work/omega.time" \
    "$OMC" --mode rust --stream --target "$TARGET" --out "$work/prog_omega" < "$work/workload.rs" \
    >"$work/omega.out" 2>"$work/omega.err" || orc=$?
  ot1="$(now_ns)"
  owall_ms=$(( (ot1 - ot0) / 1000000 ))
  [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || { echo "Input mutated during omc!" >&2; exit 5; }
  orss="$(parse_rss_kb "$work/omega.time" 2>/dev/null || echo NA)"
  if [[ "$orc" -eq 0 ]]; then
    obin_bytes="$(file_bytes "$work/prog_omega")"
    obin_sha="$(hash_file "$work/prog_omega")"
    oex0="$(now_ns)"; oex_rc=0
    if [[ "$TARGET" == "a64macos" ]]; then
      "$TIME_BIN" "$TIME_FLAG" -o "$work/omega-exec.time" "$work/prog_omega" < "$work/prog_omega.records" >"$work/omega-exec.out" 2>"$work/omega-exec.err" || oex_rc=$?
    else
      "$TIME_BIN" "$TIME_FLAG" -o "$work/omega-exec.time" "$work/prog_omega" >"$work/omega-exec.out" 2>"$work/omega-exec.err" || oex_rc=$?
    fi
    oex1="$(now_ns)"
    oex_ms=$(( (oex1 - oex0) / 1000000 ))
    oex_rss="$(parse_rss_kb "$work/omega-exec.time" 2>/dev/null || echo NA)"
    if [[ "$TARGET" == "a64macos" ]]; then
      "$VER" "$rows" < "$work/prog_omega.records" > "$work/omega.audit"
    else
      "$VER" "$rows" < "$work/prog_omega" > "$work/omega.audit"
    fi
    # Negative control: altered tail must exit 1
    "$OMC" --mode rust --stream --target "$TARGET" --out "$work/prog_omega_neg" < "$work/workload_neg.rs" >"$work/omega-neg.out" 2>"$work/omega-neg.err"
    oneg_rc=0
    if [[ "$TARGET" == "a64macos" ]]; then
      "$work/prog_omega_neg" < "$work/prog_omega_neg.records" || oneg_rc=$?
    else
      "$work/prog_omega_neg" || oneg_rc=$?
    fi
    if [[ "$oex_rc" -eq 0 && "$oneg_rc" -eq 1 ]]; then
      ostatus="PASS"
      onotes="omc --mode rust --stream --target $TARGET; audit ok; neg control exited 1"
    else
      ostatus="FAIL"
      onotes="omega exec=$oex_rc neg=$oneg_rc"
    fi
  else
    ostatus="FAIL"
    obin_bytes="NA"; obin_sha="NA"; oex_ms="NA"; oex_rss="NA"; oex_rc="NA"; oneg_rc="NA"
    onotes="omc failed (rc=$orc)"
  fi
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
    "$rung" "$rows" "$src_bytes" "$src_sha" "omega-2.1" "$ostatus" "$owall_ms" "${orss:-NA}" \
    "$obin_bytes" "$obin_sha" "$oex_ms" "${oex_rss:-NA}" "$oex_rc" "$oneg_rc" "$onotes" >> "$SUMMARY_TSV"
  echo "[omega-2.1] status=$ostatus wall_ms=$owall_ms compile_rss_kb=${orss:-NA} bin_bytes=$obin_bytes exec_ms=$oex_ms exec_rss_kb=${oex_rss:-NA} exec_rc=$oex_rc neg_rc=$oneg_rc"
  if [[ -f "$work/omega.audit" ]]; then
    echo "  Omega 2.1 independent ELF audit ($rung):"
    print_labeled_audit "$work/omega.audit"
  fi
  rm -f "$work/prog_omega" "$work/prog_omega.records" "$work/prog_omega_neg" "$work/prog_omega_neg.records" "$work/workload_neg.rs"
}

run_1b_rung() {
  prepare_1b_zst
  local zst="$DATA_DIR/1b.rs.zst"
  local rows=1000000000
  local src_bytes src_sha
  read -r _ src_bytes < "$ROOT/expected/source.count"
  src_sha="$(awk '{print $1}' "$ROOT/expected/source.sha256")"
  local work="$RUN_DIR/1b"
  mkdir -p "$work"

  echo "================================================================"
  echo "RUNG: 1b ($rows lines, $src_bytes bytes uncompressed, sha256=$src_sha)"
  echo "================================================================"

  # Record rustc honestly as NOT_RUN on 57.44 GB single file (exceeds 4 GiB SourceMap BytePos(u32) cap)
  printf "1b\t%s\t%s\t%s\trustc\tNOT_RUN\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\t%s\n" \
    "$rows" "$src_bytes" "$src_sha" "57.44 GB uncompressed single file exceeds rustc 4 GiB SourceMap BytePos(u32) limit" >> "$SUMMARY_TSV"

  # Stream zstd -dcq 1b.rs.zst directly into omc --mode rust --stream
  local ot0 ot1 owall_ms orc orss obin_bytes obin_sha oex0 oex1 oex_ms oex_rss oex_rc oneg_rc ostatus onotes
  ot0="$(now_ns)"
  orc=0
  "$TIME_BIN" "$TIME_FLAG" -o "$work/wall.time" bash -eo pipefail -c \
    'zstd -dcq < "$1" | "$2" "$3" -o "$4" "$5" --mode rust --stream --target "$6" --out "$7"' \
    _ "$zst" "$TIME_BIN" "$TIME_FLAG" "$work/compiler.time" "$OMC" "$TARGET" "$work/prog_omega" \
    >"$work/omega.out" 2>"$work/omega.err" || orc=$?
  ot1="$(now_ns)"
  owall_ms=$(( (ot1 - ot0) / 1000000 ))
  orss="$(parse_rss_kb "$work/compiler.time" 2>/dev/null || echo NA)"
  if [[ "$orc" -eq 0 ]]; then
    obin_bytes="$(file_bytes "$work/prog_omega")"
    obin_sha="$(hash_file "$work/prog_omega")"
    echo "$obin_sha  prog_omega" > "$work/program.sha256"
    oex0="$(now_ns)"; oex_rc=0
    if [[ "$TARGET" == "a64macos" ]]; then
      "$TIME_BIN" "$TIME_FLAG" -o "$work/execute.time" "$work/prog_omega" < "$work/prog_omega.records" >"$work/exec.out" 2>"$work/exec.err" || oex_rc=$?
    else
      "$TIME_BIN" "$TIME_FLAG" -o "$work/execute.time" "$work/prog_omega" >"$work/exec.out" 2>"$work/exec.err" || oex_rc=$?
    fi
    oex1="$(now_ns)"
    oex_ms=$(( (oex1 - oex0) / 1000000 ))
    oex_rss="$(parse_rss_kb "$work/execute.time" 2>/dev/null || echo NA)"
    if [[ "$TARGET" == "a64macos" ]]; then
      "$TIME_BIN" "$TIME_FLAG" -o "$work/audit.time" "$VER" "$rows" < "$work/prog_omega.records" > "$work/audit"
    else
      "$TIME_BIN" "$TIME_FLAG" -o "$work/audit.time" "$VER" "$rows" < "$work/prog_omega" > "$work/audit"
    fi
    # Verify architecture-independent audit lines against expected/arm-reference
    for line in 1 2 3 4 6 8 9 10; do
      cmp <(sed -n "${line}p" "$work/audit") <(sed -n "${line}p" "$ROOT/expected/arm-reference")
    done

    # Negative control 1: full 1B-line stream with altered final comparison (must exit 1)
    echo "Running 1B altered-tail negative control..."
    { zstd -dcq < "$zst" | head -c -128; cat "$ROOT/expected/end-negative.txt"; } | \
      "$TIME_BIN" "$TIME_FLAG" -o "$work/wrong-compile.time" "$OMC" --mode rust --stream --target "$TARGET" --out "$work/prog_wrong" \
      >"$work/wrong.out" 2>"$work/wrong.err"
    oneg_rc=0
    if [[ "$TARGET" == "a64macos" ]]; then
      "$work/prog_wrong" < "$work/prog_wrong.records" || oneg_rc=$?
    else
      "$work/prog_wrong" || oneg_rc=$?
    fi
    test "$oneg_rc" -eq 1
    if [[ "$TARGET" == "a64macos" ]]; then
      cmp -l "$work/prog_omega.records" "$work/prog_wrong.records" > "$work/diffs" || true
    else
      cmp -l "$work/prog_omega" "$work/prog_wrong" > "$work/diffs" || true
    fi
    test -s "$work/diffs"

    # Negative control 2 & 3 on 1M-line probe: altered first coefficient + malformed token at line 1000001
    echo "Running 1M-line probe negative controls (altered coefficient + malformed syntax)..."
    "$GEN" 1000000 > "$work/probe.rs"
    sed '2s/436/437/' "$work/probe.rs" | "$OMC" --mode rust --stream --target "$TARGET" --out "$work/probe_changed"
    rc_coeff=0
    if [[ "$TARGET" == "a64macos" ]]; then
      "$work/probe_changed" < "$work/probe_changed.records" || rc_coeff=$?
    else
      "$work/probe_changed" || rc_coeff=$?
    fi
    test "$rc_coeff" -eq 1
    rc_bad=0
    { cat "$work/probe.rs"; echo '@'; } | "$OMC" --mode rust --stream --target "$TARGET" --out "$work/prog_omega" 2>"$work/invalid.err" || rc_bad=$?
    test "$rc_bad" -eq 61
    grep -q 'line 1000001' "$work/invalid.err"
    # Confirm original 1B binary was NOT overwritten by malformed compile
    test "$(hash_file "$work/prog_omega")" == "$obin_sha"

    ostatus="PASS"
    onotes="zstd -dcq | omc --mode rust --stream; audit ok; 1B altered-tail=1; 1M coeff=1; 1M invalid=61; program preserved"
  else
    ostatus="FAIL"
    obin_bytes="NA"; obin_sha="NA"; oex_ms="NA"; oex_rss="NA"; oex_rc="NA"; oneg_rc="NA"
    onotes="1b omc failed (rc=$orc)"
  fi
  printf "1b\t%s\t%s\t%s\tomega-2.1\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
    "$rows" "$src_bytes" "$src_sha" "$ostatus" "$owall_ms" "${orss:-NA}" \
    "$obin_bytes" "$obin_sha" "$oex_ms" "${oex_rss:-NA}" "$oex_rc" "$oneg_rc" "$onotes" >> "$SUMMARY_TSV"
  echo "[omega-2.1 1B] status=$ostatus wall_ms=$owall_ms compile_rss_kb=${orss:-NA} bin_bytes=$obin_bytes exec_ms=$oex_ms exec_rss_kb=${oex_rss:-NA} exec_rc=$oex_rc neg_rc=$oneg_rc"
  echo "  program.sha256: $obin_sha"
  if [[ -f "$work/audit" ]]; then
    echo "  Omega 2.1 independent ELF audit (1b):"
    print_labeled_audit "$work/audit"
  fi
  rm -f "$work/prog_omega" "$work/prog_omega.records" "$work/prog_wrong" "$work/prog_wrong.records" "$work/probe.rs" "$work/probe_changed"
}

for m in "${MODES[@]}"; do
  case "$m" in
    10k) run_raw_rung 10k 10000 ;;
    100k) run_raw_rung 100k 100000 ;;
    1m) run_raw_rung 1m 1000000 ;;
    1b) run_1b_rung ;;
  esac
done

echo "================================================================"
echo "SUMMARY ($SUMMARY_TSV)"
echo "================================================================"
column -t -s $'\t' "$SUMMARY_TSV" 2>/dev/null || cat "$SUMMARY_TSV"
echo "Run directory: $RUN_DIR"
