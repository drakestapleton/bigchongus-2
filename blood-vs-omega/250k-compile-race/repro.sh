#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
#
# Reproduces the 250,000-line Blood vs. Omega side-by-side comparison recorded in run.txt:
#   1. Verifies exact SHA-256 digests of stream.om, package.blood, and main.blood.
#   2. Compiles stream.om with omc and verifies `./generate 250000` reproduces main.blood bit-for-bit.
#   3. Runs timed builds in separate clean temp directories (Pair 1: Blood -> Omega; Pair 2: Omega -> Blood)
#      and verifies each built executable exits 0.
#   4. Runs the off-camera changed-answer negative control (`25065 -> 25066`, exact SHA f76ee2a2...)
#      and verifies each rebuilt executable exits 1.
#
# Usage:
#   bash blood-vs-omega/250k-compile-race/repro.sh [OMC_PATH]
#   OMC=/path/to/omc BLOOD=/path/to/blood bash blood-vs-omega/250k-compile-race/repro.sh
#   TASKSET="taskset -c 16-19" BLOOD=/path/to/blood bash blood-vs-omega/250k-compile-race/repro.sh
set -euo pipefail

DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH= cd -- "$DIR/../.." && pwd)"

case "$(uname -sm)" in
  "Linux aarch64") OMC_TARGET="a64linux"; OMC_NAME="omc" ;;
  "Linux x86_64")  OMC_TARGET="x86linux"; OMC_NAME="omc-x86_64" ;;
  "Darwin arm64")  OMC_TARGET="a64macos"; OMC_NAME="omc-macos" ;;
  *) echo "FAIL: unsupported host $(uname -sm)" >&2; exit 2 ;;
esac

if [ "${1:-}" != "" ]; then
  OMC="$1"
elif [ -n "${OMC:-}" ]; then
  OMC="$OMC"
elif [ -x "$REPO_ROOT/tools/BigChongus-2.1/$OMC_TARGET/omc" ]; then
  OMC="$REPO_ROOT/tools/BigChongus-2.1/$OMC_TARGET/omc"
elif [ -x "$REPO_ROOT/../omega-mv/seed/out/$OMC_NAME" ]; then
  OMC="$REPO_ROOT/../omega-mv/seed/out/$OMC_NAME"
elif command -v omc >/dev/null 2>&1; then
  OMC="$(command -v omc)"
else
  echo "FAIL: omc not found (pass OMC path, set OMC=..., put omc on PATH, or place ../omega-mv/seed/out/$OMC_NAME)" >&2
  exit 1
fi

[ -x "$OMC" ] || { echo "FAIL: omc binary not executable: $OMC" >&2; exit 1; }

if [ "${BLOOD+set}" = set ]; then
  BLOOD_BIN="$BLOOD"
else
  BLOOD_BIN="$(command -v blood 2>/dev/null || true)"
fi

if [ -n "$BLOOD_BIN" ] && [ ! -x "$BLOOD_BIN" ]; then
  echo "FAIL: BLOOD is not executable: $BLOOD_BIN" >&2
  exit 1
fi

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

now_ns() {
  local v
  v="$(date +%s%N 2>/dev/null || true)"
  case "$v" in
    *[!0-9]*|"") printf '%s000000000\n' "$(date +%s)" ;;
    *) printf '%s\n' "$v" ;;
  esac
}

fmt_ms() {
  local ns="$1"
  awk -v ns="$ns" 'BEGIN { printf "%.3f s (%.1f ms)", ns / 1e9, ns / 1e6 }'
}

EXPECTED_STREAM_SHA="8046b07fc42f26aea61e0f39adf4f792ddc96347708ab3f706d3e9b940a24303"
EXPECTED_PKG_SHA="bbb5dfdc8bb7814f69ece8f6667c25f8c26f1b11d2fb267e15e6285d3d0e73d9"
EXPECTED_MAIN_SHA="f5de1a0d1c91a66e2d80204f941e2e5e1b4a1558eb86851b9de3de3b7fe9448f"
EXPECTED_CTRL_SHA="f76ee2a2674809d3f446c4f7e2357bd6cfe7dc6e5d5cc1ca5b3e02511040844b"

echo "=== 1. Verify frozen input SHA-256 digests ==="
got_stream="$(sha256_file "$DIR/stream.om")"
got_pkg="$(sha256_file "$DIR/package.blood")"
got_main="$(sha256_file "$DIR/main.blood")"
[ "$got_stream" = "$EXPECTED_STREAM_SHA" ] || { echo "FAIL: stream.om sha mismatch: $got_stream" >&2; exit 1; }
[ "$got_pkg" = "$EXPECTED_PKG_SHA" ]       || { echo "FAIL: package.blood sha mismatch: $got_pkg" >&2; exit 1; }
[ "$got_main" = "$EXPECTED_MAIN_SHA" ]     || { echo "FAIL: main.blood sha mismatch: $got_main" >&2; exit 1; }
echo "PASS stream.om     $got_stream"
echo "PASS package.blood $got_pkg"
echo "PASS main.blood    $got_main ($(wc -l < "$DIR/main.blood" | tr -d ' ') lines, $(wc -c < "$DIR/main.blood" | tr -d ' ') bytes)"
echo "OMC:   $OMC ($(sha256_file "$OMC"))"
if [ -n "$BLOOD_BIN" ]; then
  echo "BLOOD: $BLOOD_BIN ($(sha256_file "$BLOOD_BIN"), $("$BLOOD_BIN" --version))"
else
  echo "BLOOD: NOT_RUN (blood not on PATH; set BLOOD=/path/to/blood for side-by-side timing)"
fi

W="$(mktemp -d "${TMPDIR:-/tmp}/blood_vs_omega.XXXXXX")"
trap 'rm -rf "$W"' EXIT INT TERM

echo "=== 2. Verify stream.om reproduces main.blood bit-for-bit ==="
if [ "$OMC_TARGET" = "a64linux" ]; then
  "$OMC" --out "$W/generate" < "$DIR/stream.om"
else
  { printf 'target %s\n' "$OMC_TARGET"; cat "$DIR/stream.om"; } > "$W/stream_host.om"
  "$OMC" --out "$W/generate" < "$W/stream_host.om"
fi
chmod 755 "$W/generate"
if [ "$OMC_TARGET" = "a64macos" ]; then
  codesign -s - -f "$W/generate" >/dev/null 2>&1
fi
"$W/generate" 250000 > "$W/gen_main.blood"
cmp -s "$W/gen_main.blood" "$DIR/main.blood" || { echo "FAIL: generated main.blood differs from committed main.blood" >&2; exit 1; }
echo "PASS generator bit-exact match ($(sha256_file "$W/gen_main.blood"))"

run_omega_pair() {
  local label="$1"
  local d="$W/$label"
  mkdir -p "$d"
  cp "$DIR/main.blood" "$DIR/package.blood" "$d/"
  local t0 t1 dt rc app_sha
  t0="$(now_ns)"
  (cd "$d" && ${TASKSET:-} "$OMC" --mode rust --stream --target "$OMC_TARGET" --out app < main.blood)
  t1="$(now_ns)"
  dt=$((t1 - t0))
  rc=0
  if [ "$OMC_TARGET" = "a64macos" ]; then
    (cd "$d" && ./app < app.records) || rc=$?
  else
    (cd "$d" && ./app) || rc=$?
  fi
  [ "$rc" -eq 0 ] || { echo "FAIL: $label omega ./app exited $rc" >&2; exit 1; }
  app_sha="$(sha256_file "$d/app")"
  echo "PASS $label omega: build $(fmt_ms "$dt"), exit=$rc, app_sha256=$app_sha"
}

run_blood_pair() {
  local label="$1"
  local d="$W/$label"
  mkdir -p "$d"
  cp "$DIR/main.blood" "$DIR/package.blood" "$d/"
  local t0 t1 dt rc app_sha
  t0="$(now_ns)"
  (cd "$d" && ${TASKSET:-} "$BLOOD_BIN" build main -o app >/dev/null)
  t1="$(now_ns)"
  dt=$((t1 - t0))
  rc=0
  (cd "$d" && ./app) || rc=$?
  [ "$rc" -eq 0 ] || { echo "FAIL: $label blood ./app exited $rc" >&2; exit 1; }
  app_sha="$(sha256_file "$d/app")"
  echo "PASS $label blood: build $(fmt_ms "$dt"), exit=$rc, app_sha256=$app_sha"
}

echo "=== 3. Side-by-side timed builds (Pair 1: Blood -> Omega; Pair 2: Omega -> Blood) ==="
if [ -n "$BLOOD_BIN" ]; then
  run_blood_pair pair1_blood
fi
run_omega_pair pair1_omega
run_omega_pair pair2_omega
if [ -n "$BLOOD_BIN" ]; then
  run_blood_pair pair2_blood
fi

echo "=== 4. Off-camera negative control (25065 -> 25066, expect exit 1) ==="
CTRL_DIR="$W/control"
mkdir -p "$CTRL_DIR"
cp "$DIR/package.blood" "$CTRL_DIR/"
sed 's/if answer + 10000 != 25065 { return 1; };/if answer + 10000 != 25066 { return 1; };/' "$DIR/main.blood" > "$CTRL_DIR/main.blood"
got_ctrl="$(sha256_file "$CTRL_DIR/main.blood")"
[ "$got_ctrl" = "$EXPECTED_CTRL_SHA" ] || { echo "FAIL: control main.blood sha mismatch: $got_ctrl" >&2; exit 1; }
echo "PASS control main.blood $got_ctrl"

(cd "$CTRL_DIR" && "$OMC" --mode rust --stream --target "$OMC_TARGET" --out omc-check < main.blood)
omc_rc=0
if [ "$OMC_TARGET" = "a64macos" ]; then
  (cd "$CTRL_DIR" && ./omc-check < omc-check.records) || omc_rc=$?
else
  (cd "$CTRL_DIR" && ./omc-check) || omc_rc=$?
fi
[ "$omc_rc" -eq 1 ] || { echo "FAIL: control omc-check expected exit 1, got $omc_rc" >&2; exit 1; }
echo "PASS control omc-check exit=$omc_rc sha256=$(sha256_file "$CTRL_DIR/omc-check")"

if [ -n "$BLOOD_BIN" ]; then
  (cd "$CTRL_DIR" && "$BLOOD_BIN" build main -o blood-check >/dev/null)
  blood_rc=0
  (cd "$CTRL_DIR" && ./blood-check) || blood_rc=$?
  [ "$blood_rc" -eq 1 ] || { echo "FAIL: control blood-check expected exit 1, got $blood_rc" >&2; exit 1; }
  echo "PASS control blood-check exit=$blood_rc sha256=$(sha256_file "$CTRL_DIR/blood-check")"
fi

echo "BLOOD_VS_OMEGA_250K PASS"
