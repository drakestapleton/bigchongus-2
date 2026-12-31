#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
#
# The whole BigChongus in one command:
#     bash chongus.sh            every benchmark this machine can run
#     BIG=1 bash chongus.sh      also the 1-billion-line run (11.8 GB download, 35 GB free)
#     bash chongus.sh maze hutter    only the named ones      (bash chongus.sh list)
# Each benchmark ends PASS, FAIL or NOT_RUN. NOT_RUN always says why.
# Exit code is 1 if anything FAILed. Logs: chongus-results-<time>/
set -u
export LC_ALL=C
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
cd "$ROOT" || exit 2
OUT="${OUT:-$ROOT/chongus-results-$(date -u +%Y%m%dT%H%M%SZ)}"
LIMIT="${LIMIT:-3600}"   # seconds allowed per benchmark
ARCH="$(uname -s) $(uname -m)"
W="$(mktemp -d "${TMPDIR:-/tmp}/chongus.XXXXXX")"
trap 'rm -rf "$W"' EXIT
export W ROOT

ALL="rebuild blood250k bloodcpp rust big crucible1 crucible2 slowsort maze perf kernels prime primerace hutter inference energy math q36 starpc starpcrace"
[ "${1:-}" = list ] && { printf '%s\n' $ALL; exit 0; }
PICK="${*:-$ALL}"
for p in $PICK; do case " $ALL " in *" $p "*) ;; *) echo "unknown benchmark: $p (bash chongus.sh list)" >&2; exit 2 ;; esac; done
mkdir -p "$OUT"

# one Omega 2.1.3 for every benchmark, checked by SHA-256
if [ -z "${OMC:-}" ]; then
  case "$ARCH" in
    "Linux aarch64") a=omc;        s=e972431d503df779f6e9d7d0813af2945097e2f4478b6ca5acf465c0afa0ca67 ;;
    "Linux x86_64")  a=omc-x86_64; s=b86bbffb56087864af704c0481d02a135727aa410a933359bf27ab59023e94df ;;
    *) echo "set OMC=/path/to/omc (the automatic download covers Linux only)" >&2; exit 2 ;;
  esac
  mkdir -p "$W/bin"
  curl -fsSL -o "$W/bin/omc" "https://github.com/drakestapleton/omega-mv/releases/download/v2.1.3/$a" || { echo "FAIL: could not download omc" >&2; exit 2; }
  [ "$(sha256sum "$W/bin/omc" | cut -d' ' -f1)" = "$s" ] || { echo "FAIL: omc SHA-256 mismatch" >&2; exit 2; }
  chmod 755 "$W/bin/omc"; OMC="$W/bin/omc"
fi
export OMC
export PATH="$(dirname "$OMC"):$PATH"

{ echo "date_utc $(date -u +%FT%TZ)"; echo "system   $(uname -srm)"; echo "cpus     $(getconf _NPROCESSORS_ONLN)"
  echo "commit   $(git rev-parse HEAD 2>/dev/null || echo unknown)"; echo "omc      $(sha256sum "$OMC" 2>/dev/null | cut -d' ' -f1)"; } | tee "$OUT/env.txt"
: > "$OUT/scoreboard.tsv"

mark(){ printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >> "$OUT/scoreboard.tsv"; printf '%-10s %-8s %5ss  %s\n' "$1" "$2" "$3" "$4"; }
# bench NAME "reason it cannot run here (empty if it can)" 'commands'
bench(){
  local name="$1" why="$2" cmd="$3" t0 rc
  case " $PICK " in *" $name "*) ;; *) return 0 ;; esac
  if [ -n "$why" ]; then mark "$name" NOT_RUN 0 "$why"; return 0; fi
  t0=$(date +%s)
  timeout "$LIMIT" bash -c "set -euo pipefail; cd \"\$ROOT\"; $cmd" > "$OUT/$name.log" 2>&1; rc=$?
  if [ $rc = 0 ]; then mark "$name" PASS $(($(date +%s)-t0)) "$name.log"
  elif [ $rc = 75 ]; then mark "$name" NOT_RUN $(($(date +%s)-t0)) "$(grep -m1 '^NOT_RUN race' "$OUT/$name.log" || echo "see $name.log")"
  else mark "$name" FAIL $(($(date +%s)-t0)) "exit $rc, see $name.log"; fi
}
need(){ for c in "$@"; do command -v "$c" >/dev/null 2>&1 || { echo "needs $c"; return; }; done; }
linux(){ case "$ARCH" in Linux*) ;; *) echo "Linux only" ;; esac; }
first(){ for r in "$@"; do [ -n "$r" ] && { echo "$r"; return; }; done; }

bench rebuild "$(linux)" 'OUT="'"$OUT"'/rebuild" bash blood-vs-omega/rebuild-race/race.sh'
bench blood250k "" 'bash blood-vs-omega/250k-compile-race/repro.sh "$OMC"'
bench bloodcpp "$(case "$ARCH" in "Darwin arm64"|"Linux aarch64") ;; *) echo "needs ARM64" ;; esac)" 'bash blood-vs-omega/omega-blood-m2/repro.sh'
bench rust "$(need rustc)" './scripts/bench.sh ladder'
bench big "$([ "${BIG:-0}" = 1 ] || echo "set BIG=1 (11.8 GB download, 35 GB free disk)")" './scripts/bench.sh 1b --source hf --skip-rustc'
bench crucible1 "" 'sh crucible/gate_crucible.sh; only=omega; command -v gcc >/dev/null && only=$only,cpp_gcc; command -v rustc >/dev/null && only=$only,rust_llvm; command -v go >/dev/null && only=$only,go; sh crucible/run.sh --size 262144 --rounds 3 --only $only'
bench crucible2 "" 'sh crucible/run_v2.sh --profile quick --mode pure --only omega --rounds 1 --warmup 0'
bench slowsort "$(first "$(linux)" "$(need g++ rustc curl)")" 'sh benchmarks/slow-sort/build.sh --out "$W/slow/omega_sort"; sh benchmarks/slow-sort/run_bench.sh --phase all --work "$W/slow" --timeout 60'
bench maze "$(first "$(linux)" "$(need rustc)")" 'sh benchmarks/maze-race/run_bench.sh --phase all --work "$W/maze" --omc "$OMC"'
bench perf "" 'sh benchmarks/omc-perf/run.sh --rounds 3'
bench kernels "$(first "$(linux)" "$(need gcc)")" 'for k in arith branch fib isort leafcall matmul sieve; do "$OMC" < benchmarks/omc-efficiency/kernels/$k.om > "$W/$k.om.bin"; chmod +x "$W/$k.om.bin"; gcc -O3 -o "$W/$k.c.bin" benchmarks/omc-efficiency/kernels/$k.c; diff <("$W/$k.om.bin" 2>/dev/null) <("$W/$k.c.bin" 2>/dev/null); echo "PASS $k"; done'
bench prime "$(linux)" 'b=benchmarks/prime-race; bash $b/build.sh test; bash $b/build.sh faithful "$W/cpu_faithful"; "$W/cpu_faithful" --limit 1000000 --min-seconds 5 --bitmap-out "$W/primes.bits"'
bench primerace "$(first "$(linux)" "$(need git)" "$([ "$(uname -m)" = aarch64 ] || echo 'aarch64 only')")" 'bash benchmarks/prime-race/vs-blood.sh'
bench hutter "$(first "$(linux)" "$(need python3)")" '"$OMC" < benchmarks/hutter/hutter.om > "$W/hutter"; chmod +x "$W/hutter"; "$W/hutter" < README.md > "$W/a.omh"; "$W/hutter" d < "$W/a.omh" > "$W/a.md"; cmp README.md "$W/a.md"; python3 -c "import sys;p=sys.argv[1];b=bytearray(open(p,\"rb\").read());b[len(b)//2]^=255;open(p+\".bad\",\"wb\").write(b)" "$W/a.omh"; if "$W/hutter" d < "$W/a.omh.bad" >/dev/null 2>&1; then echo "corrupt archive was accepted"; exit 1; fi; echo PASS'
bench inference "$(linux)" 'd=benchmarks/inference-cost; (echo om2; sed "/^om2\$/d" $d/io.om; sed "/^om2\$/d" $d/scorer.om) | "$OMC" > "$W/scorer"; chmod +x "$W/scorer"; printf "version 2\nattempts 2\ntask01 om plain 1 1 0 1 10 111 37 148\ntask02 om plain 1 1 0 1 12 105 41 146\n" | "$W/scorer"; rc=0; printf "version 2\nattempts 1\ntask01 om plain 1 1 1 1 10 111 37 148\n" | "$W/scorer" || rc=$?; [ $rc = 2 ]'
bench energy "$(linux)" 'for u in energy_reduce test_trial; do "$OMC" < benchmarks/energy-h2h/$u.om > "$W/$u"; chmod +x "$W/$u"; done; cd "$W"; ./energy_reduce --self-test; ./test_trial v > clean.csv; ./test_trial V > clean.tsv; ./energy_reduce clean.csv clean.tsv | grep "^VERDICT=VALID$"; for m in P Q C A M D O H N U X g d s b a z w; do case $m in [a-z]) ./test_trial $m > bad; set -- bad clean.tsv ;; *) ./test_trial $m > bad; set -- clean.csv bad ;; esac; rc=0; ./energy_reduce "$@" >/dev/null || rc=$?; [ $rc = 1 ] || { echo "bad input $m: exit $rc"; exit 1; }; done; echo "PASS 18 bad inputs rejected"'
bench math "$(need evidentia_kernel_v2)" 'evidentia_kernel_v2 --verify-v2 benchmarks/math-discovery/refutation.omev2 --no-axioms; evidentia_kernel_v2 --selftest'
bench q36 "$([ -n "${OMEGA:-}" ] || echo "set OMEGA=/path/to/omega-mv checkout")" 'cd benchmarks/q36-conformance; OUT="$W/q36" OMEGA="$OMEGA" make -sf check.mk "$W/q36/control" "$W/q36/pulsebits"; "$W/q36/control"; "$W/q36/pulsebits"'
bench starpc "$(first "$(linux)" "$(need python3)")" 'bash benchmarks/starpc-race/check.sh'
bench starpcrace "$(first "$(linux)" "$(need git gcc python3 go cargo)" "$([ "$(getconf _NPROCESSORS_ONLN)" -ge 4 ] || echo 'needs 4 cpus')")" 'LANGS="go rust" ROUNDS=3 WORK="$W/starpc" bash benchmarks/starpc-race/vs-starpc.sh'

# control charts: this run's speeds against every recorded run on the same machine.
# RECORD=1 adds this run to CHONGUS_HISTORY.tsv (append only).
utc=$(date -u +%FT%TZ); commit=${CHONGUS_COMMIT:-$(git rev-parse --short HEAD 2>/dev/null || echo unknown)}
machine="${CHONGUS_MACHINE:-$(uname -m)-$(getconf _NPROCESSORS_ONLN)cpu}"; osha=$(sha256sum "$OMC" 2>/dev/null | cut -c1-16)
point(){ printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$utc" "$commit" "$machine" "$osha" "$1" "$2" >> "$OUT/points.tsv"; }
: > "$OUT/points.tsv"
if [ -f "$OUT/rebuild/summary.txt" ]; then
  for t in omega:clean omega:oneline; do v=$(awk -v t="$t" '$1==t{print $2; exit}' "$OUT/rebuild/summary.txt"); [ -n "$v" ] && point "$t-ms" "$v"; done
fi
if [ -f "$OUT/primerace.log" ]; then   # charted as time per pass, so lower is better
  v=$(awk '$2=="aien-cpu-c-base" && $1+0>0 {printf "%.1f", 1000000/$1; exit}' "$OUT/primerace.log"); [ -n "$v" ] && point omega:prime-us-per-pass "$v"
  v=$(awk '$2=="aien-cpu-omega-fast" && $1+0>0 {printf "%.1f", 1000000/$1; exit}' "$OUT/primerace.log"); [ -n "$v" ] && point omega:prime-fast-us-per-pass "$v"
  v=$(awk '$2=="aien-cpu-faithful" && $1+0>0 {printf "%.1f", 1000000/$1; exit}' "$OUT/primerace.log"); [ -n "$v" ] && point omega:prime-faithful-us-per-pass "$v"
  v=$(awk '$2=="aien-cpu-wheel30" && $1+0>0 {printf "%.1f", 1000000/$1; exit}' "$OUT/primerace.log"); [ -n "$v" ] && point omega:prime-wheel-us-per-pass "$v"
fi
awk -F'\t' '$2=="PASS"{print $1 "\t" $3}' "$OUT/scoreboard.tsv" | while IFS="$(printf '\t')" read -r name secs; do point "$name-seconds" "$secs"; done
bash "$ROOT/scripts/measure.sh" "$OMC" "$utc" "$commit" "$machine" >> "$OUT/points.tsv" 2>"$OUT/broken.log"
cat "$ROOT/CHONGUS_HISTORY.tsv" "$OUT/points.tsv" 2>/dev/null > "$OUT/history.tsv"
echo; sh "$ROOT/scripts/control.sh" "$OUT/history.tsv" "$OUT/control"
if [ "${RECORD:-0}" = 1 ]; then cat "$OUT/points.tsv" >> "$ROOT/CHONGUS_HISTORY.tsv"; echo "recorded in CHONGUS_HISTORY.tsv"; fi

p=$(grep -c "	PASS	" "$OUT/scoreboard.tsv"); f=$(grep -c "	FAIL	" "$OUT/scoreboard.tsv"); n=$(grep -c "	NOT_RUN	" "$OUT/scoreboard.tsv")
echo
echo "BIG CHONGUS: $p PASS, $f FAIL, $n NOT_RUN   ($OUT/scoreboard.tsv)"
[ "$f" = 0 ]
