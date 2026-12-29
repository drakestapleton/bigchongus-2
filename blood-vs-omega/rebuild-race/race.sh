#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
#
# Omega 2.1.3 vs Blood 0.0.26 rebuild race. One command, Linux aarch64 or x86_64:
#     bash blood-vs-omega/rebuild-race/race.sh
# Downloads both released compilers, checks their SHA-256, builds the same
# 250,000-line file with each, and checks every executable's exit code.
#   N=15            runs per test (default 5)
#   OMC=/path       use your own omc        BLOOD=/path   use your own blood
#   OUT=/path       where results.tsv goes (default: a new directory here)
set -euo pipefail
export LC_ALL=C

DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
FIX="$DIR/../250k-compile-race"
N="${N:-5}"
OUT="${OUT:-$PWD/rebuild-race-results-$(date -u +%Y%m%dT%H%M%SZ)}"

fail(){ echo "FAIL: $*" >&2; exit 1; }
sha(){ sha256sum "$1" | cut -d' ' -f1; }
want(){ [ "$(sha "$1")" = "$2" ] || fail "SHA-256 mismatch for $1: got $(sha "$1")"; }

case "$(uname -sm)" in
  "Linux aarch64") TARGET=a64linux; OMC_ASSET=omc; BLOOD_ARCH=linux-arm64
    OMC_SHA=e972431d503df779f6e9d7d0813af2945097e2f4478b6ca5acf465c0afa0ca67
    BLOOD_SHA=5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870 ;;
  "Linux x86_64") TARGET=x86linux; OMC_ASSET=omc-x86_64; BLOOD_ARCH=linux-x86_64
    OMC_SHA=b86bbffb56087864af704c0481d02a135727aa410a933359bf27ab59023e94df
    BLOOD_SHA=48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6 ;;
  *) fail "this race runs on Linux aarch64 or x86_64 (yours: $(uname -sm))" ;;
esac
for c in curl tar sha256sum awk sed sort; do command -v "$c" >/dev/null || fail "missing $c"; done

W="$(mktemp -d "${TMPDIR:-/tmp}/rebuild-race.XXXXXX")"
trap 'rm -rf "$W"' EXIT
mkdir -p "$OUT"
R="$OUT/results.tsv"; : > "$R"

want "$FIX/main.blood" f5de1a0d1c91a66e2d80204f941e2e5e1b4a1558eb86851b9de3de3b7fe9448f
want "$FIX/package.blood" bbb5dfdc8bb7814f69ece8f6667c25f8c26f1b11d2fb267e15e6285d3d0e73d9

if [ -z "${OMC:-}" ]; then
  OMC="$W/omc"
  curl -fsSL -o "$OMC" "https://github.com/drakestapleton/omega-mv/releases/download/v2.1.3/$OMC_ASSET"
  want "$OMC" "$OMC_SHA"; chmod 755 "$OMC"
fi
if [ -z "${BLOOD:-}" ]; then
  curl -fsSL -o "$W/blood.tar.gz" "https://github.com/anomalyco/blood/releases/download/v0.0.26/blood-0.0.26-$BLOOD_ARCH.tar.gz"
  want "$W/blood.tar.gz" "$BLOOD_SHA"
  mkdir "$W/blood"; tar -xzf "$W/blood.tar.gz" -C "$W/blood"
  BLOOD="$(find "$W/blood" -maxdepth 2 -type f -name blood | head -1)"
  [ -n "$BLOOD" ] || fail "no blood binary in the archive"
fi

{
  echo "date_utc  $(date -u +%FT%TZ)"
  echo "system    $(uname -srm)"
  echo "cpus      $(getconf _NPROCESSORS_ONLN)"
  echo "load      $(cut -d' ' -f1-3 /proc/loadavg)"
  echo "omc       $(sha "$OMC")"
  echo "blood     $(sha "$BLOOD")  $("$BLOOD" --version)"
  echo "input     $(wc -l < "$FIX/main.blood") lines, $(wc -c < "$FIX/main.blood") bytes"
  echo "runs      $N"
} | tee "$OUT/env.txt"

mkdir "$W/src"; cp "$FIX/main.blood" "$FIX/package.blood" "$W/src/"

# one-line edit: change one constant in a function near the middle of the file.
# The edit changes the answer, so an edited program must exit 1.
L=125000
while ! sed -n "${L}p" "$W/src/main.blood" | grep -q " \* .* + "; do L=$((L+1)); done
edit(){ sed "${L}s/\* [0-9]* + /* $1 + /" "$W/src/main.blood"; }

now(){ date +%s%N; }
row(){ awk -v t="$1" -v i="$2" -v a="$3" -v b="$4" 'BEGIN{printf "%s\t%s\t%.2f\n",t,i,(b-a)/1e6}' >> "$R"; }
ran(){ local rc=0; (cd "$1" && ./app >/dev/null 2>&1) || rc=$?; [ "$rc" = "$2" ] || fail "$3: program exited $rc, expected $2"; }
fresh(){ rm -rf "$1"; cp -r "$W/src" "$1"; sync "$1/main.blood"; }

omega_build(){ (cd "$1" && "$OMC" --mode rust --stream --target "$TARGET" --out app < main.blood); }
blood_build(){ (cd "$1" && "$BLOOD" build main "--$2" -o app >/dev/null 2>"$W/err") || { cat "$W/err" >&2; return 1; }; }

for i in $(seq 1 "$N"); do
  echo "run $i of $N"
  for m in dev release; do
    d="$W/b-$m"; export XDG_CACHE_HOME="$W/cache-$m"; rm -rf "$XDG_CACHE_HOME"; fresh "$d"
    a=$(now); blood_build "$d" $m; b=$(now); ran "$d" 0 "blood $m clean"; row blood-$m:clean $i $a $b
    a=$(now); blood_build "$d" $m; b=$(now); ran "$d" 0 "blood $m no change"; row blood-$m:nochange $i $a $b
    edit $((100+i)) > "$d/main.blood"; sync "$d/main.blood"
    a=$(now); blood_build "$d" $m; b=$(now); ran "$d" 1 "blood $m one-line edit"; row blood-$m:oneline $i $a $b
  done
  d="$W/b-check"; export XDG_CACHE_HOME="$W/cache-check"; rm -rf "$XDG_CACHE_HOME"; fresh "$d"
  a=$(now); (cd "$d" && "$BLOOD" check main >/dev/null 2>"$W/err") || fail "blood check"; b=$(now); row blood-check:clean $i $a $b
  edit $((100+i)) > "$d/main.blood"; sync "$d/main.blood"
  a=$(now); (cd "$d" && "$BLOOD" check main >/dev/null 2>"$W/err") || fail "blood check after edit"; b=$(now); row blood-check:oneline $i $a $b
  d="$W/o"; fresh "$d"
  a=$(now); omega_build "$d"; b=$(now); ran "$d" 0 "omega clean"; row omega:clean $i $a $b
  edit $((100+i)) > "$d/main.blood"; sync "$d/main.blood"
  a=$(now); omega_build "$d"; b=$(now); ran "$d" 1 "omega one-line edit"; row omega:oneline $i $a $b
done

# side by side: how many Omega builds finish while Blood does one clean dev build
d="$W/b-side"; export XDG_CACHE_HOME="$W/cache-side"; fresh "$d"; fresh "$W/o"
blood_build "$d" dev & bp=$!
count=0
while kill -0 $bp 2>/dev/null; do
  omega_build "$W/o"
  kill -0 $bp 2>/dev/null && count=$((count+1))
done
wait $bp || fail "side by side blood build"
ran "$d" 0 "side by side blood"; ran "$W/o" 0 "side by side omega"

median(){ awk -F'\t' -v t="$1" '$1==t{print $3}' "$R" | sort -n | awk '{v[NR]=$1} END{print (NR%2)?v[(NR+1)/2]:(v[NR/2]+v[NR/2+1])/2}'; }
ratio(){ awk -v a="$1" -v b="$2" 'BEGIN{printf "%.2f",a/b}'; }
oc=$(median omega:clean); oe=$(median omega:oneline)
{
  echo
  echo "median build time in ms (lower is faster)"
  printf '%-24s %10s %12s\n' test ms "vs Omega"
  printf '%-24s %10s %12s\n' omega:clean "$oc" 1.00x
  printf '%-24s %10s %12s\n' omega:oneline "$oe" 1.00x
  for t in dev:clean release:clean; do v=$(median blood-$t); printf '%-24s %10s %11sx\n' blood-$t "$v" "$(ratio $v $oc)"; done
  for t in dev:oneline release:oneline check:oneline dev:nochange release:nochange; do v=$(median blood-$t); printf '%-24s %10s %11sx\n' blood-$t "$v" "$(ratio $v $oe)"; done
  echo "(a ratio under 1.00x means Blood was faster: it skips work when nothing changed)"
  echo
  echo "side by side: $count Omega builds finished during one Blood dev build"
  if [ -x /usr/bin/time ]; then
    fresh "$W/o"; (cd "$W/o" && /usr/bin/time -f %M -o "$W/rss" "$OMC" --mode rust --stream --target "$TARGET" --out app < main.blood) && echo "peak memory, omega:     $(cat "$W/rss") KiB"
    export XDG_CACHE_HOME="$W/cache-rss"; fresh "$W/b-rss"; (cd "$W/b-rss" && /usr/bin/time -f %M -o "$W/rss" "$BLOOD" build main --dev -o app >/dev/null 2>&1) && echo "peak memory, blood dev: $(cat "$W/rss") KiB"
  else
    echo "peak memory: NOT_RUN (no /usr/bin/time)"
  fi
  echo "PASS: every build ran and every exit code matched"
} | tee "$OUT/summary.txt"
echo "results: $OUT"
