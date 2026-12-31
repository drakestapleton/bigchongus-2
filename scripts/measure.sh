#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
#
# Measure ONE Omega compiler on the fixed crucible programs.
#     bash scripts/measure.sh OMC UTC COMMIT MACHINE
# stdout: history rows  utc commit machine omc_sha256 metric value  (ms, lower is better)
# A program that does not build or gives the wrong answer adds no speed point;
# it is counted in "broken-programs" and named on stderr.
set -u
export LC_ALL=C
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
OMC="$1"; UTC="$2"; COMMIT="$3"; MACHINE="$4"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
SHA="$(sha256sum "$OMC" | cut -c1-16)"
PIN=""; command -v taskset >/dev/null && PIN="taskset -c $(( $(getconf _NPROCESSORS_ONLN) - 1 ))"
broken=0

row(){ printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$UTC" "$COMMIT" "$MACHINE" "$SHA" "$1" "$2"; }
now(){ date +%s%N; }
ms(){ awk -v a="$1" -v b="$2" 'BEGIN{printf "%.3f", (b-a)/1e6}'; }
bad(){ broken=$((broken+1)); echo "broken $COMMIT $1: $2" >&2; }
med(){ sort -n | awk '{v[NR]=$1} END{print v[int((NR+1)/2)]}'; }

# prog NAME SOURCE CHECK(exact|token) EXPECT STDIN ARG
prog(){
  local name="$1" src="$2" mode="$3" want="$4" in="$5" arg="$6" a b i rc
  a=$(now); timeout 60 $PIN "$OMC" < "$src" > "$T/bin" 2>/dev/null; rc=$?; b=$(now)
  [ $rc = 0 ] && [ -s "$T/bin" ] || { bad "$name" "does not compile (exit $rc)"; return; }
  local cms; cms=$(ms "$a" "$b"); chmod +x "$T/bin"; : > "$T/t"
  for i in 1 2 3; do
    a=$(now); timeout 60 $PIN "$T/bin" ${arg:+"$arg"} < "$in" > "$T/out" 2>/dev/null; rc=$?; b=$(now)
    if [ "$mode" = exact ]; then cmp -s "$T/out" "$want"; else grep -qw -- "$want" "$T/out"; fi \
      || { bad "$name" "wrong output (exit $rc)"; return; }
    echo "$(ms "$a" "$b")" >> "$T/t"
  done
  row "$name-compile-ms" "$cms"; row "$name-run-ms" "$(med < "$T/t")"
}

P="$ROOT/benchmarks/omc-perf"
prog crucible1 "$ROOT/crucible/omega/crucible.om" exact "$ROOT/crucible/expect/262144.txt" /dev/null 262144
for n in binary_trees dyn_dispatch fannkuch fibonacci hashmap mandelbrot matmul matmul_neon nbody push_bytes sieve sort spectral_norm strings threaded_interp; do
  prog "$n" "$P/forge/$n.om" exact "$P/forge/$n.expect" /dev/null ""
done
while read -r n want in; do
  prog "$n" "$P/fire/$n.om" token "$want" /dev/null "${in:+$P/fire/$in}"   # w6 takes its word list as a file name
done <<'LIST'
w1_isqrt_fsqrt 854373294
w2_ilog10_clz 108340083
w3_queens9 352
w4_stride 875517672
w5_modexp 371891436
w6_lev_myers 554324 levenshtein-words.txt
w7_adler_neon 1295265896
LIST

# the 250,000-line build
case "$(uname -m)" in x86_64) tgt=x86linux ;; *) tgt=a64linux ;; esac
: > "$T/t"; ok=1
for i in 1 2 3; do
  a=$(now); timeout 60 $PIN "$OMC" --mode rust --stream --target $tgt --out "$T/app" < "$ROOT/blood-vs-omega/250k-compile-race/main.blood" >/dev/null 2>&1 || ok=0; b=$(now)
  echo "$(ms "$a" "$b")" >> "$T/t"
done
if [ $ok = 1 ]; then row build-250k-compile-ms "$(med < "$T/t")"; else bad build-250k "does not build"; fi
row broken-programs "$broken"
