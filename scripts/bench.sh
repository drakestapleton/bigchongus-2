#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
# BigChongus 2: Side-by-side rustc vs Omega 2.1 benchmark runner.
# Compiles the exact same Rust file (byte-for-byte verified before and after
# each compiler) with rustc (-C opt-level=0) and Omega 2.1 (omc --mode rust --stream).
#
# Self-contained offline defaults:
# - Cold-bootstraps omc from source (seed/omega-from-seed.sh) if no omc binary exists.
# - Compiles generate (source/stream.om), verify (source/layout*.om), and
#   gen_independent (source/gen_independent.om) directly from source with omc.
# - Uses committed workloads/10k.rs directly and generates 100k/1m offline (zero HF downloads).
# - GNU/BSD time is strictly optional (falls back to shell timer with RSS=NOT_MEASURED).
if [ -z "${BASH_VERSION:-}" ]; then exec bash "$0" "$@"; fi
set -euo pipefail
export LC_ALL=C TZ=UTC

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HF_BASE="${BIGCHONGUS_HF_BASE:-https://huggingface.co/datasets/drakestapleton/bigchongus-billion-lines/resolve/main}"
KIT_DIR="${BIGCHONGUS_KIT_DIR:-$ROOT/tools/BigChongus-2.1}"
DATA_DIR="${BIGCHONGUS_DATA_DIR:-$ROOT/data}"
OUT_BASE="${BIGCHONGUS_OUT_DIR:-$ROOT/results}"
RUSTC_TIMEOUT="${RUSTC_TIMEOUT:-600}"
MODES=()
FETCH_MODE="local"  # local | auto | hf | gen
SKIP_RUSTC=0
OMC_ARG=""
FORCE_BOOTSTRAP=0
INDEPENDENT=0
IND_SEED="987654"
IND_LINES="25000"
ANY_FAIL=0

usage() {
  cat <<'EOF'
Usage: scripts/bench.sh [options] [rungs...]

Rungs: 10k, 100k, 1m, 1b, ladder (default when --independent not set: 10k 100k 1m)
Options:
  --omc PATH             Path to omc compiler binary (default: auto-discover or cold-bootstrap from seed/)
  --bootstrap            Force cold-bootstrap of omc from seed/omega-from-seed.sh before running
  --independent          Generate & verify an unseen seed-driven Rust workload (source/gen_independent.om)
  --seed N               Unsigned 64-bit seed for --independent (default: 987654; implies --independent)
  --lines L              Line count >= 9 for --independent (default: 25000; implies --independent)
  --kit-dir DIR          Optional path to extracted BigChongus-2.1 kit
  --data-dir DIR         Path to generated/cached .rs / .rs.zst files (default: ./data)
  --out-dir DIR          Directory for run output receipts (default: ./results)
  --rustc-timeout SEC    Timeout per rustc invocation (default: 600)
  --source local|auto|hf|gen
                         Workload source policy (default: local = zero Hugging Face downloads)
  --skip-rustc           Run Omega 2.1 only (useful for 1b-only checks)
  -h, --help             Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --omc) OMC_ARG="$2"; shift 2 ;;
    --bootstrap) FORCE_BOOTSTRAP=1; shift ;;
    --independent) INDEPENDENT=1; shift ;;
    --seed) IND_SEED="$2"; INDEPENDENT=1; shift 2 ;;
    --lines) IND_LINES="$2"; INDEPENDENT=1; shift 2 ;;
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

case "$FETCH_MODE" in
  local|auto|hf|gen) ;;
  *) echo "Invalid --source '$FETCH_MODE' (expected local, auto, hf, or gen)" >&2; exit 2 ;;
esac

if [[ "$INDEPENDENT" -eq 1 ]]; then
  if [[ ! "$IND_SEED" =~ ^[0-9]+$ ]]; then
    echo "Invalid --seed '$IND_SEED' (expected unsigned integer)" >&2
    exit 2
  fi
  if [[ ! "$IND_LINES" =~ ^[0-9]+$ ]] || [[ "$IND_LINES" -lt 9 ]]; then
    echo "Invalid --lines '$IND_LINES' (expected integer >= 9)" >&2
    exit 2
  fi
fi

if [[ ${#MODES[@]} -eq 0 && "$INDEPENDENT" -eq 0 ]]; then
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

trim_last_128() {
  local f="$1" sz
  sz="$(file_bytes "$f")"
  head -c "$((sz - 128))" "$f"
}

now_ms() {
  local ns
  ns="$(date +%s%N 2>/dev/null || true)"
  if [[ "$ns" =~ ^[0-9]{12,}$ ]]; then
    echo "$((ns / 1000000))"
  else
    echo "$(( $(date +%s) * 1000 ))"
  fi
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

# Optional GNU / BSD time detection (never abort when missing)
TIME_MODE="none"
TIME_BIN=""
TIME_FLAG=""

probe_timer_bin() {
  local cand="$1" probe_file
  [[ -n "$cand" && -x "$cand" ]] || return 1
  probe_file="$(mktemp)"
  if "$cand" -v -o "$probe_file" true >/dev/null 2>&1 && grep -q 'Maximum resident set size' "$probe_file" 2>/dev/null; then
    rm -f "$probe_file"
    TIME_MODE="gnu"
    TIME_BIN="$cand"
    TIME_FLAG="-v"
    return 0
  fi
  if "$cand" -l true >/dev/null 2>"$probe_file" && grep -q 'maximum resident set size' "$probe_file" 2>/dev/null; then
    rm -f "$probe_file"
    TIME_MODE="bsd"
    TIME_BIN="$cand"
    TIME_FLAG="-l"
    return 0
  fi
  rm -f "$probe_file"
  return 1
}

detect_timer() {
  if [[ "${BIGCHONGUS_TIME_BIN+x}" == "x" ]]; then
    if [[ "$BIGCHONGUS_TIME_BIN" == "none" || -z "$BIGCHONGUS_TIME_BIN" ]]; then
      TIME_MODE="none"; TIME_BIN=""; TIME_FLAG=""
      return 0
    fi
    if probe_timer_bin "$BIGCHONGUS_TIME_BIN"; then
      return 0
    fi
    TIME_MODE="none"; TIME_BIN=""; TIME_FLAG=""
    return 0
  fi
  if probe_timer_bin "/usr/bin/time"; then
    return 0
  fi
  local gtime_path=""
  gtime_path="$(command -v gtime 2>/dev/null || true)"
  if [[ -n "$gtime_path" ]] && probe_timer_bin "$gtime_path"; then
    return 0
  fi
  TIME_MODE="none"; TIME_BIN=""; TIME_FLAG=""
}

detect_timer
if [[ "$TIME_MODE" == "none" ]]; then
  echo "Note: GNU/BSD time not available; using portable shell timer (RSS recorded as NOT_MEASURED)." >&2
fi

parse_rss_kb() {
  local file="$1" val=""
  if [[ "$TIME_MODE" == "none" || ! -f "$file" ]]; then
    echo "NOT_MEASURED"
    return 0
  fi
  if [[ "$TIME_MODE" == "bsd" ]]; then
    val="$(awk '/maximum resident set size/ {printf "%d", $1/1024; exit}' "$file" 2>/dev/null || true)"
  else
    val="$(awk -F': ' '/Maximum resident set size/ {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}' "$file" 2>/dev/null || true)"
  fi
  if [[ -n "$val" ]]; then
    echo "$val"
  else
    echo "NOT_MEASURED"
  fi
}

run_with_timeout() {
  local secs="$1"; shift
  if [[ "$secs" -le 0 ]]; then
    "$@"
  elif command -v timeout >/dev/null 2>&1; then
    timeout --kill-after=10s "$secs" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then
    gtimeout --kill-after=10s "$secs" "$@"
  else
    "$@"
  fi
}

# Run a command with optional timeout and optional GNU/BSD time capture.
# Redirects stdin from $in_file when non-empty (pass "-" to inherit /dev/null or caller stdin).
run_timed() {
  local time_file="$1" out_file="$2" err_file="$3" timeout_sec="$4" in_file="$5"
  shift 5
  local rc=0
  if [[ "$TIME_MODE" == "gnu" ]]; then
    if [[ -n "$in_file" ]]; then
      run_with_timeout "$timeout_sec" "$TIME_BIN" -v -o "$time_file" "$@" < "$in_file" >"$out_file" 2>"$err_file" || rc=$?
    else
      run_with_timeout "$timeout_sec" "$TIME_BIN" -v -o "$time_file" "$@" >"$out_file" 2>"$err_file" || rc=$?
    fi
  elif [[ "$TIME_MODE" == "bsd" ]]; then
    if [[ -n "$in_file" ]]; then
      run_with_timeout "$timeout_sec" "$TIME_BIN" -l "$@" < "$in_file" >"$out_file" 2>"$time_file" || rc=$?
    else
      run_with_timeout "$timeout_sec" "$TIME_BIN" -l "$@" >"$out_file" 2>"$time_file" || rc=$?
    fi
    cp "$time_file" "$err_file" 2>/dev/null || true
  else
    printf 'NOT_MEASURED\n' > "$time_file"
    if [[ -n "$in_file" ]]; then
      run_with_timeout "$timeout_sec" "$@" < "$in_file" >"$out_file" 2>"$err_file" || rc=$?
    else
      run_with_timeout "$timeout_sec" "$@" >"$out_file" 2>"$err_file" || rc=$?
    fi
  fi
  return "$rc"
}

download_optional_kit() {
  mkdir -p "$(dirname "$KIT_DIR")"
  local tgz="$(dirname "$KIT_DIR")/BigChongus-2.1-native.tar.gz"
  local expected_sha
  expected_sha="$(awk '{print $1}' "$ROOT/expected/BigChongus-2.1-native.tar.gz.sha256" 2>/dev/null || true)"
  if [[ ! -f "$tgz" ]]; then
    echo "Downloading pinned Omega 2.1.0 RC kit from Hugging Face (--source $FETCH_MODE)..."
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

resolve_omc() {
  if [[ "$FORCE_BOOTSTRAP" -eq 1 ]]; then
    echo "Cold-bootstrapping omc from source via sh seed/omega-from-seed.sh..."
    (cd "$ROOT" && sh seed/omega-from-seed.sh)
    OMC="$ROOT/seed/out/omc"
    OMC_ORIGIN="cold-bootstrap (seed/omega-from-seed.sh)"
    return 0
  fi
  if [[ -n "$OMC_ARG" ]]; then
    [[ -x "$OMC_ARG" ]] || { echo "Specified --omc is not executable: $OMC_ARG" >&2; exit 2; }
    OMC="$OMC_ARG"
    OMC_ORIGIN="explicit (--omc)"
    return 0
  fi
  if [[ -n "${OMC:-}" && -x "$OMC" ]]; then
    OMC_ORIGIN="environment (OMC)"
    return 0
  fi
  if [[ "$TARGET" == "a64macos" && -x "$ROOT/seed/out/omc-macos" ]]; then
    OMC="$ROOT/seed/out/omc-macos"
    OMC_ORIGIN="local seed/out/omc-macos"
    return 0
  fi
  if [[ -x "$ROOT/seed/out/omc" ]]; then
    OMC="$ROOT/seed/out/omc"
    OMC_ORIGIN="local seed/out/omc"
    return 0
  fi
  if [[ "$TARGET" == "x86linux" && -x "$ROOT/seed/out/omc-x86_64" ]]; then
    OMC="$ROOT/seed/out/omc-x86_64"
    OMC_ORIGIN="local seed/out/omc-x86_64"
    return 0
  fi
  if [[ -x "$KIT_DIR/$TARGET/omc" ]]; then
    OMC="$KIT_DIR/$TARGET/omc"
    OMC_ORIGIN="local kit ($KIT_DIR/$TARGET/omc)"
    return 0
  fi
  if [[ "$TARGET" == "a64linux" || "$TARGET" == "x86linux" ]] && [[ -f "$ROOT/seed/omega-from-seed.sh" ]]; then
    echo "No prebuilt omc found; cold-bootstrapping from source via sh seed/omega-from-seed.sh..."
    (cd "$ROOT" && sh seed/omega-from-seed.sh)
    OMC="$ROOT/seed/out/omc"
    OMC_ORIGIN="auto cold-bootstrap (seed/omega-from-seed.sh)"
    return 0
  fi
  if [[ "$FETCH_MODE" == "hf" || "$FETCH_MODE" == "auto" ]]; then
    download_optional_kit
    OMC="$KIT_DIR/$TARGET/omc"
    OMC_ORIGIN="huggingface kit ($FETCH_MODE)"
    return 0
  fi
  echo "No omc binary available for $TARGET in offline mode." >&2
  echo "On Linux aarch64/x86_64, ensure seed/omega-from-seed.sh is present." >&2
  echo "On macOS arm64, cross-build seed/out/omc-macos from Linux ('sh seed/omega-from-seed.sh --cross-macos'), pass --omc PATH, or pass --source hf." >&2
  exit 3
}

compile_om_tool() {
  local src="$1" out="$2"
  if [[ "$TARGET" == "x86linux" ]]; then
    { printf 'target x86linux\n'; cat "$src"; } | "$OMC" > "$out.tmp"
  elif [[ "$TARGET" == "a64macos" ]]; then
    { printf 'target a64macos\n'; cat "$src"; } | "$OMC" > "$out.tmp"
  else
    "$OMC" < "$src" > "$out.tmp"
  fi
  chmod 755 "$out.tmp"
  mv -f "$out.tmp" "$out"
}

OMC_ORIGIN=""
resolve_omc
[[ -x "$OMC" ]] || { echo "Resolved omc is not executable: $OMC" >&2; exit 3; }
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
TOOL_DIR="$RUN_DIR/bin"
mkdir -p "$TOOL_DIR"
SUMMARY_TSV="$RUN_DIR/summary.tsv"
META_TXT="$RUN_DIR/environment.txt"

# Always compile pure-Omega helper tools from in-repo source/*.om with $OMC (zero prebuilt tool binaries)
GEN="$TOOL_DIR/generate"
VER="$TOOL_DIR/verify"
GEN_IND="$TOOL_DIR/gen_independent"
compile_om_tool "$ROOT/source/stream.om" "$GEN"
if [[ "$TARGET" == "a64linux" ]]; then
  compile_om_tool "$ROOT/source/layout-spark.om" "$VER"
elif [[ "$TARGET" == "x86linux" ]]; then
  compile_om_tool "$ROOT/source/layout.om" "$VER"
else
  compile_om_tool "$ROOT/source/layout-apple.om" "$VER"
fi
if [[ "$INDEPENDENT" -eq 1 ]]; then
  compile_om_tool "$ROOT/source/gen_independent.om" "$GEN_IND"
fi

{
  echo "started_utc=$(date -u +%FT%TZ)"
  echo "target=$TARGET"
  echo "uname=$(uname -smr)"
  echo "cpu=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^[ \t]*//' || true)"
  echo "lscpu_model=$(lscpu 2>/dev/null | awk -F: '/Model name:/ {gsub(/^[ \t]+/, "", $2); print $2}' | paste -sd ',' - || sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)"
  echo "cpus=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo unknown)"
  echo "mem_kb=$(awk '/MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || sysctl -n hw.memsize 2>/dev/null || echo unknown)"
  echo "timer_mode=$TIME_MODE"
  echo "fetch_mode=$FETCH_MODE"
  echo "omc_binary=$(basename "$OMC") ($TARGET)"
  echo "omc_origin=$OMC_ORIGIN"
  echo "omc_sha256=$OMC_SHA"
  echo "rustc_version=$RUSTC_VER"
  echo "rustc_sha256=$RUSTC_SHA"
  echo "rustc_timeout_sec=$RUSTC_TIMEOUT"
  echo "driver_sha256=$(hash_file "$ROOT/driver.rs")"
} | tee "$META_TXT"

printf "rung\tlines\tsource_bytes\tsource_sha256\tcompiler\tstatus\tcompile_wall_ms\tcompile_rss_kb\tbinary_bytes\tbinary_sha256\texec_wall_ms\texec_rss_kb\texec_exit\tneg_exit\tnotes\n" > "$SUMMARY_TSV"

RUNG_SRC=""
prepare_rung_raw() {
  local rung="$1" rows="$2"
  local exp_sha exp_rows exp_bytes got_sha got_rows got_bytes
  exp_sha="$(awk '{print $1}' "$ROOT/expected/${rung}.sha256")"
  read -r exp_rows exp_bytes < "$ROOT/expected/${rung}.count"

  # Use committed in-repo workloads/10k.rs directly when present (strict hash verification!)
  if [[ "$rung" == "10k" && -f "$ROOT/workloads/10k.rs" ]]; then
    got_sha="$(hash_file "$ROOT/workloads/10k.rs")"
    read -r got_rows got_bytes < <(wc -lc < "$ROOT/workloads/10k.rs")
    if [[ "$got_sha" != "$exp_sha" || "$got_rows" != "$exp_rows" || "$got_bytes" != "$exp_bytes" ]]; then
      echo "Verification failed for in-repo workloads/10k.rs (sha=$got_sha expected=$exp_sha, count=${got_rows}/${got_bytes} expected=${exp_rows}/${exp_bytes})" >&2
      exit 5
    fi
    RUNG_SRC="$ROOT/workloads/10k.rs"
    return 0
  fi

  local dest="$DATA_DIR/${rung}.rs"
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
        "$GEN" "$rows" > "$dest.tmp"
        mv -f "$dest.tmp" "$dest"
      fi
    else
      "$GEN" "$rows" > "$dest.tmp"
      mv -f "$dest.tmp" "$dest"
    fi
  fi
  got_sha="$(hash_file "$dest")"
  read -r got_rows got_bytes < <(wc -lc < "$dest")
  if [[ "$got_sha" != "$exp_sha" || "$got_rows" != "$exp_rows" || "$got_bytes" != "$exp_bytes" ]]; then
    echo "Verification failed for $dest (sha=$got_sha expected=$exp_sha)" >&2
    exit 5
  fi
  RUNG_SRC="$dest"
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
      echo "Generating 1,000,000,000 lines locally and compressing with zstd -1 (pass --source hf to download precompressed 1b.rs.zst instead)..."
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
  local src="$RUNG_SRC"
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
  { trim_last_128 "$src"; cat "$ROOT/expected/${rung}-negative.txt"; } > "$work/workload_neg.rs"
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
    t0="$(now_ms)"
    rc=0
    run_timed "$work/rustc.time" "$work/rustc.out" "$work/rustc.err" "$RUSTC_TIMEOUT" "" \
      "$RUSTC_BIN" -C opt-level=0 "$work/driver.rs" -o "$work/prog_rustc" || rc=$?
    t1="$(now_ms)"
    wall_ms=$((t1 - t0))
    [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || { echo "Input mutated during rustc!" >&2; exit 5; }
    rss="$(parse_rss_kb "$work/rustc.time")"
    if [[ "$rc" -eq 0 ]]; then
      bin_bytes="$(file_bytes "$work/prog_rustc")"
      bin_sha="$(hash_file "$work/prog_rustc")"
      ex0="$(now_ms)"; ex_rc=0
      run_timed "$work/rustc-exec.time" "$work/rustc-exec.out" "$work/rustc-exec.err" 0 "" \
        "$work/prog_rustc" || ex_rc=$?
      ex1="$(now_ms)"
      ex_ms=$((ex1 - ex0))
      ex_rss="$(parse_rss_kb "$work/rustc-exec.time")"
      if [[ "$ex_rc" -ne 0 ]]; then
        status="FAIL_EXEC"
        ANY_FAIL=1
        neg_rc="NOT_RUN"
        notes="rustc compiled but executable exited $ex_rc"
      else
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
            ANY_FAIL=1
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
      ANY_FAIL=1
      bin_bytes="NA"; bin_sha="NA"; ex_ms="NA"; ex_rss="NA"; ex_rc="NA"; neg_rc="NA"
      notes="rustc failed (rc=$rc)"
    fi
    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
      "$rung" "$rows" "$src_bytes" "$src_sha" "rustc" "$status" "$wall_ms" "$rss" \
      "$bin_bytes" "$bin_sha" "$ex_ms" "$ex_rss" "$ex_rc" "$neg_rc" "$notes" >> "$SUMMARY_TSV"
    echo "[rustc]     status=$status wall_ms=$wall_ms compile_rss_kb=$rss bin_bytes=$bin_bytes exec_ms=$ex_ms exec_rss_kb=$ex_rss exec_rc=$ex_rc neg_rc=$neg_rc"
    rm -f "$work/prog_rustc"
  else
    printf "%s\t%s\t%s\t%s\t%s\t%s\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\t%s\n" \
      "$rung" "$rows" "$src_bytes" "$src_sha" "rustc" "NOT_RUN" "skipped or rustc unavailable" >> "$SUMMARY_TSV"
  fi

  # --- 3. Side B: Omega 2.1 (omc --mode rust --stream) on exact same bytes ---
  [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || exit 5
  local ot0 ot1 owall_ms orc orss obin_bytes obin_sha oex0 oex1 oex_ms oex_rss oex_rc oneg_rc ostatus onotes
  ot0="$(now_ms)"
  orc=0
  run_timed "$work/omega.time" "$work/omega.out" "$work/omega.err" 0 "$work/workload.rs" \
    "$OMC" --mode rust --stream --target "$TARGET" --out "$work/prog_omega" || orc=$?
  ot1="$(now_ms)"
  owall_ms=$((ot1 - ot0))
  [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || { echo "Input mutated during omc!" >&2; exit 5; }
  orss="$(parse_rss_kb "$work/omega.time")"
  if [[ "$orc" -eq 0 ]]; then
    obin_bytes="$(file_bytes "$work/prog_omega")"
    obin_sha="$(hash_file "$work/prog_omega")"
    oex0="$(now_ms)"; oex_rc=0
    if [[ "$TARGET" == "a64macos" ]]; then
      run_timed "$work/omega-exec.time" "$work/omega-exec.out" "$work/omega-exec.err" 0 "$work/prog_omega.records" \
        "$work/prog_omega" || oex_rc=$?
    else
      run_timed "$work/omega-exec.time" "$work/omega-exec.out" "$work/omega-exec.err" 0 "" \
        "$work/prog_omega" || oex_rc=$?
    fi
    oex1="$(now_ms)"
    oex_ms=$((oex1 - oex0))
    oex_rss="$(parse_rss_kb "$work/omega-exec.time")"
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
      ANY_FAIL=1
      onotes="omega exec=$oex_rc neg=$oneg_rc"
    fi
  else
    ostatus="FAIL"
    ANY_FAIL=1
    obin_bytes="NA"; obin_sha="NA"; oex_ms="NA"; oex_rss="NA"; oex_rc="NA"; oneg_rc="NA"
    onotes="omc failed (rc=$orc)"
  fi
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
    "$rung" "$rows" "$src_bytes" "$src_sha" "omega-2.1" "$ostatus" "$owall_ms" "$orss" \
    "$obin_bytes" "$obin_sha" "$oex_ms" "$oex_rss" "$oex_rc" "$oneg_rc" "$onotes" >> "$SUMMARY_TSV"
  echo "[omega-2.1] status=$ostatus wall_ms=$owall_ms compile_rss_kb=$orss bin_bytes=$obin_bytes exec_ms=$oex_ms exec_rss_kb=$oex_rss exec_rc=$oex_rc neg_rc=$oneg_rc"
  if [[ -f "$work/omega.audit" ]]; then
    echo "  Omega 2.1 independent ELF audit ($rung):"
    print_labeled_audit "$work/omega.audit"
  fi
  rm -f "$work/prog_omega" "$work/prog_omega.records" "$work/prog_omega_neg" "$work/prog_omega_neg.records" "$work/workload_neg.rs"
}

run_independent_rung() {
  local seed="$1" rows="$2"
  local rung="independent-s${seed}-${rows}"
  local work="$RUN_DIR/$rung"
  mkdir -p "$work"
  cp "$ROOT/driver.rs" "$work/driver.rs"

  "$GEN_IND" "$seed" "$rows" 2 > "$work/meta.txt"
  "$GEN_IND" "$seed" "$rows" 0 > "$work/workload.rs"
  "$GEN_IND" "$seed" "$rows" 1 > "$work/workload_neg.rs"

  local got_rows src_bytes src_sha neg_sha
  read -r got_rows src_bytes < <(wc -lc < "$work/workload.rs")
  if [[ "$got_rows" != "$rows" ]]; then
    echo "Independent generator line count mismatch: got $got_rows expected $rows" >&2
    exit 5
  fi
  src_sha="$(hash_file "$work/workload.rs")"
  neg_sha="$(hash_file "$work/workload_neg.rs")"
  if [[ "$src_sha" == "$neg_sha" ]]; then
    echo "Independent negative control did not mutate source!" >&2
    exit 5
  fi

  local prefix init_v mod_v off_v exp_v
  prefix="$(awk -F= '$1=="prefix"{print $2}' "$work/meta.txt")"
  init_v="$(awk -F= '$1=="init"{print $2}' "$work/meta.txt")"
  mod_v="$(awk -F= '$1=="mod"{print $2}' "$work/meta.txt")"
  off_v="$(awk -F= '$1=="check_off"{print $2}' "$work/meta.txt")"
  exp_v="$(awk -F= '$1=="expected"{print $2}' "$work/meta.txt")"

  echo "================================================================"
  echo "INDEPENDENT RUNG: seed=$seed lines=$rows bytes=$src_bytes sha256=$src_sha"
  echo "  derived: prefix=$prefix init=$init_v mod=$mod_v check_off=$off_v expected=$exp_v neg_sha256=$neg_sha"
  echo "================================================================"

  # --- Side A: rustc (-C opt-level=0) ---
  if [[ "$SKIP_RUSTC" -eq 0 && -n "$RUSTC_BIN" ]]; then
    local t0 t1 wall_ms rc rss bin_bytes bin_sha ex0 ex1 ex_ms ex_rss ex_rc neg_rc status notes
    t0="$(now_ms)"
    rc=0
    run_timed "$work/rustc.time" "$work/rustc.out" "$work/rustc.err" "$RUSTC_TIMEOUT" "" \
      "$RUSTC_BIN" -C opt-level=0 "$work/driver.rs" -o "$work/prog_rustc" || rc=$?
    t1="$(now_ms)"
    wall_ms=$((t1 - t0))
    [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || { echo "Input mutated during rustc!" >&2; exit 5; }
    rss="$(parse_rss_kb "$work/rustc.time")"
    if [[ "$rc" -eq 0 ]]; then
      bin_bytes="$(file_bytes "$work/prog_rustc")"
      bin_sha="$(hash_file "$work/prog_rustc")"
      ex0="$(now_ms)"; ex_rc=0
      run_timed "$work/rustc-exec.time" "$work/rustc-exec.out" "$work/rustc-exec.err" 0 "" \
        "$work/prog_rustc" || ex_rc=$?
      ex1="$(now_ms)"
      ex_ms=$((ex1 - ex0))
      ex_rss="$(parse_rss_kb "$work/rustc-exec.time")"
      if [[ "$ex_rc" -ne 0 ]]; then
        status="FAIL_EXEC"
        ANY_FAIL=1
        neg_rc="NOT_RUN"
        notes="rustc independent positive exited $ex_rc"
      else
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
            notes="independent seed=$seed prefix=$prefix expected=$exp_v; neg exited 1"
          else
            status="FAIL_NEG"
            ANY_FAIL=1
            notes="rustc independent negative exited $neg_rc (expected 1)"
          fi
        else
          status="PASS"
          neg_rc="SKIPPED_SLOW"
          notes="independent seed=$seed positive ok; rustc neg skipped (>120s)"
        fi
      fi
    elif [[ "$rc" -eq 124 || "$rc" -eq 137 ]]; then
      status="TIMEOUT"
      bin_bytes="NA"; bin_sha="NA"; ex_ms="NA"; ex_rss="NA"; ex_rc="NA"; neg_rc="NA"
      notes="rustc hit ${RUSTC_TIMEOUT}s timeout (rc=$rc)"
    else
      status="FAIL"
      ANY_FAIL=1
      bin_bytes="NA"; bin_sha="NA"; ex_ms="NA"; ex_rss="NA"; ex_rc="NA"; neg_rc="NA"
      notes="rustc failed (rc=$rc)"
    fi
    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
      "$rung" "$rows" "$src_bytes" "$src_sha" "rustc" "$status" "$wall_ms" "$rss" \
      "$bin_bytes" "$bin_sha" "$ex_ms" "$ex_rss" "$ex_rc" "$neg_rc" "$notes" >> "$SUMMARY_TSV"
    echo "[rustc]     status=$status wall_ms=$wall_ms compile_rss_kb=$rss bin_bytes=$bin_bytes exec_ms=$ex_ms exec_rss_kb=$ex_rss exec_rc=$ex_rc neg_rc=$neg_rc"
    rm -f "$work/prog_rustc"
  else
    printf "%s\t%s\t%s\t%s\t%s\t%s\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\t%s\n" \
      "$rung" "$rows" "$src_bytes" "$src_sha" "rustc" "NOT_RUN" "skipped or rustc unavailable" >> "$SUMMARY_TSV"
  fi

  # --- Side B: Omega 2.1 (omc --mode rust --stream) on exact same unseen bytes ---
  [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || exit 5
  local ot0 ot1 owall_ms orc orss obin_bytes obin_sha oex0 oex1 oex_ms oex_rss oex_rc oneg_rc ostatus onotes
  ot0="$(now_ms)"
  orc=0
  run_timed "$work/omega.time" "$work/omega.out" "$work/omega.err" 0 "$work/workload.rs" \
    "$OMC" --mode rust --stream --target "$TARGET" --out "$work/prog_omega" || orc=$?
  ot1="$(now_ms)"
  owall_ms=$((ot1 - ot0))
  [[ "$(hash_file "$work/workload.rs")" == "$src_sha" ]] || { echo "Input mutated during omc!" >&2; exit 5; }
  orss="$(parse_rss_kb "$work/omega.time")"
  if [[ "$orc" -eq 0 ]]; then
    obin_bytes="$(file_bytes "$work/prog_omega")"
    obin_sha="$(hash_file "$work/prog_omega")"
    oex0="$(now_ms)"; oex_rc=0
    if [[ "$TARGET" == "a64macos" ]]; then
      run_timed "$work/omega-exec.time" "$work/omega-exec.out" "$work/omega-exec.err" 0 "$work/prog_omega.records" \
        "$work/prog_omega" || oex_rc=$?
    else
      run_timed "$work/omega-exec.time" "$work/omega-exec.out" "$work/omega-exec.err" 0 "" \
        "$work/prog_omega" || oex_rc=$?
    fi
    oex1="$(now_ms)"
    oex_ms=$((oex1 - oex0))
    oex_rss="$(parse_rss_kb "$work/omega-exec.time")"
    "$OMC" --mode rust --stream --target "$TARGET" --out "$work/prog_omega_neg" < "$work/workload_neg.rs" >"$work/omega-neg.out" 2>"$work/omega-neg.err"
    oneg_rc=0
    if [[ "$TARGET" == "a64macos" ]]; then
      "$work/prog_omega_neg" < "$work/prog_omega_neg.records" || oneg_rc=$?
    else
      "$work/prog_omega_neg" || oneg_rc=$?
    fi
    if [[ "$oex_rc" -eq 0 && "$oneg_rc" -eq 1 ]]; then
      ostatus="PASS"
      onotes="independent seed=$seed prefix=$prefix expected=$exp_v; neg exited 1"
    else
      ostatus="FAIL"
      ANY_FAIL=1
      onotes="omega independent exec=$oex_rc neg=$oneg_rc"
    fi
  else
    ostatus="FAIL"
    ANY_FAIL=1
    obin_bytes="NA"; obin_sha="NA"; oex_ms="NA"; oex_rss="NA"; oex_rc="NA"; oneg_rc="NA"
    onotes="omc failed (rc=$orc)"
  fi
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
    "$rung" "$rows" "$src_bytes" "$src_sha" "omega-2.1" "$ostatus" "$owall_ms" "$orss" \
    "$obin_bytes" "$obin_sha" "$oex_ms" "$oex_rss" "$oex_rc" "$oneg_rc" "$onotes" >> "$SUMMARY_TSV"
  echo "[omega-2.1] status=$ostatus wall_ms=$owall_ms compile_rss_kb=$orss bin_bytes=$obin_bytes exec_ms=$oex_ms exec_rss_kb=$oex_rss exec_rc=$oex_rc neg_rc=$oneg_rc"
  rm -f "$work/prog_omega" "$work/prog_omega.records" "$work/prog_omega_neg" "$work/prog_omega_neg.records" "$work/workload.rs" "$work/workload_neg.rs"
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

  printf "1b\t%s\t%s\t%s\trustc\tNOT_RUN\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\t%s\n" \
    "$rows" "$src_bytes" "$src_sha" "57.44 GB uncompressed single file exceeds rustc 4 GiB SourceMap BytePos(u32) limit" >> "$SUMMARY_TSV"

  local ot0 ot1 owall_ms orc orss obin_bytes obin_sha oex0 oex1 oex_ms oex_rss oex_rc oneg_rc ostatus onotes
  ot0="$(now_ms)"
  orc=0
  if [[ "$TIME_MODE" == "gnu" ]]; then
    bash -eo pipefail -c \
      'zstd -dcq < "$1" | "$2" -v -o "$3" "$4" --mode rust --stream --target "$5" --out "$6"' \
      _ "$zst" "$TIME_BIN" "$work/compiler.time" "$OMC" "$TARGET" "$work/prog_omega" \
      >"$work/omega.out" 2>"$work/omega.err" || orc=$?
  elif [[ "$TIME_MODE" == "bsd" ]]; then
    bash -eo pipefail -c \
      'zstd -dcq < "$1" | "$2" -l "$3" --mode rust --stream --target "$4" --out "$5"' \
      _ "$zst" "$TIME_BIN" "$OMC" "$TARGET" "$work/prog_omega" \
      >"$work/omega.out" 2>"$work/compiler.time" || orc=$?
  else
    printf 'NOT_MEASURED\n' > "$work/compiler.time"
    bash -eo pipefail -c \
      'zstd -dcq < "$1" | "$2" --mode rust --stream --target "$3" --out "$4"' \
      _ "$zst" "$OMC" "$TARGET" "$work/prog_omega" \
      >"$work/omega.out" 2>"$work/omega.err" || orc=$?
  fi
  ot1="$(now_ms)"
  owall_ms=$((ot1 - ot0))
  orss="$(parse_rss_kb "$work/compiler.time")"
  if [[ "$orc" -eq 0 ]]; then
    obin_bytes="$(file_bytes "$work/prog_omega")"
    obin_sha="$(hash_file "$work/prog_omega")"
    echo "$obin_sha  prog_omega" > "$work/program.sha256"
    oex0="$(now_ms)"; oex_rc=0
    if [[ "$TARGET" == "a64macos" ]]; then
      run_timed "$work/execute.time" "$work/exec.out" "$work/exec.err" 0 "$work/prog_omega.records" \
        "$work/prog_omega" || oex_rc=$?
    else
      run_timed "$work/execute.time" "$work/exec.out" "$work/exec.err" 0 "" \
        "$work/prog_omega" || oex_rc=$?
    fi
    oex1="$(now_ms)"
    oex_ms=$((oex1 - oex0))
    oex_rss="$(parse_rss_kb "$work/execute.time")"
    if [[ "$TARGET" == "a64macos" ]]; then
      "$VER" "$rows" < "$work/prog_omega.records" > "$work/audit"
    else
      "$VER" "$rows" < "$work/prog_omega" > "$work/audit"
    fi
    for line in 1 2 3 4 6 8 9 10; do
      cmp <(sed -n "${line}p" "$work/audit") <(sed -n "${line}p" "$ROOT/expected/arm-reference")
    done

    echo "Running 1B altered-tail negative control..."
    { zstd -dcq < "$zst" | head -c "$((src_bytes - 128))"; cat "$ROOT/expected/end-negative.txt"; } | \
      "$OMC" --mode rust --stream --target "$TARGET" --out "$work/prog_wrong" \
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
    test "$(hash_file "$work/prog_omega")" == "$obin_sha"

    ostatus="PASS"
    onotes="zstd -dcq | omc --mode rust --stream; audit ok; 1B altered-tail=1; 1M coeff=1; 1M invalid=61; program preserved"
  else
    ostatus="FAIL"
    ANY_FAIL=1
    obin_bytes="NA"; obin_sha="NA"; oex_ms="NA"; oex_rss="NA"; oex_rc="NA"; oneg_rc="NA"
    onotes="1b omc failed (rc=$orc)"
  fi
  printf "1b\t%s\t%s\t%s\tomega-2.1\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" \
    "$rows" "$src_bytes" "$src_sha" "$ostatus" "$owall_ms" "$orss" \
    "$obin_bytes" "$obin_sha" "$oex_ms" "$oex_rss" "$oex_rc" "$oneg_rc" "$onotes" >> "$SUMMARY_TSV"
  echo "[omega-2.1 1B] status=$ostatus wall_ms=$owall_ms compile_rss_kb=$orss bin_bytes=$obin_bytes exec_ms=$oex_ms exec_rss_kb=$oex_rss exec_rc=$oex_rc neg_rc=$oneg_rc"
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

if [[ "$INDEPENDENT" -eq 1 ]]; then
  run_independent_rung "$IND_SEED" "$IND_LINES"
fi

echo "================================================================"
echo "SUMMARY ($SUMMARY_TSV)"
echo "================================================================"
column -t -s $'\t' "$SUMMARY_TSV" 2>/dev/null || cat "$SUMMARY_TSV"
echo "Run directory: $RUN_DIR"
exit "$ANY_FAIL"
