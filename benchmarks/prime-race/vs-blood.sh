#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton
# Omega vs Blood vs C++ in Dave Plummer's Prime Drag Race: primes to 1,000,000,
# one thread, 5 s per run, same core, entries alternated. Other people's code is
# downloaded from its authors at a pinned commit and is not copied into this repo.
#   bash benchmarks/prime-race/vs-blood.sh        CORE=15 ROUNDS=5 by default
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
CORE=${CORE:-$(lscpu -e=CPU,MAXMHZ | awk 'NR>1 && $2+0>=m {m=$2+0; c=$1} END {print c}')}
ROUNDS=${ROUNDS:-5}
BLOOD_PR=16b51fe58d255258cc5bd65d4402092b02a8c678   # PrimeBlood, by alexziskind1 (BSD-3-Clause)
[ "$(uname -m)" = aarch64 ] || { echo "NOT_RUN: tested on Linux aarch64 only"; exit 3; }
CXX=$(command -v clang++ || command -v clang++-18) CC=$(command -v clang || command -v clang-18)
mkdir "$W/bin"; ln -s "$CC" "$W/bin/clang"; export PATH="$W/bin:$PATH" BLOOD_TOOLCHAIN=local BLOOD_OBJ_CACHE=0

fetch() { curl -fsSL --retry 3 -o "$2" "$1"; echo "$3  $2" | sha256sum -c --quiet -; }
fetch https://github.com/drakestapleton/omega-mv/releases/download/v2.1.3/omc "$W/omc" e972431d503df779f6e9d7d0813af2945097e2f4478b6ca5acf465c0afa0ca67
chmod +x "$W/omc"
(cat "$here/prime_race_impl.om"; sed '/^om2$/d' "$here/cpu_base.om"; sed '/^om2$/d' "$here/cpu_base_main.om") | "$W/omc" > "$W/omega"; chmod +x "$W/omega"
# cpu_fast.om is a different class from "base": relabel its result line, then check it first.
relabel() { sed 's/aien-cpu-c-base;/aien-cpu-omega-fast;/; s/;algorithm=base,faithful=yes,/;algorithm=other,faithful=no,/; s/cpu-c-base/cpu-omega-fast/g; s/\\"algorithm\\": \\"base\\"/\\"algorithm\\": \\"other\\"/; s/\\"faithful\\": \\"yes\\"/\\"faithful\\": \\"no\\"/' "$here/prime_race_impl.om"; sed '/^om2$/d' "$here/cpu_fast.om"; }
(cat "$here/prime_race_impl.om"; sed '/^om2$/d' "$here/cpu_fast.om"; sed '/^om2$/d' "$here/tests/prime_race_host_test.om") | "$W/omc" > "$W/fast_test"; chmod +x "$W/fast_test"; "$W/fast_test" | tail -2
(relabel; sed '/^om2$/d' "$here/cpu_base_main.om") | "$W/omc" > "$W/omega_fast"; chmod +x "$W/omega_fast"

git init -q "$W/P"; git -C "$W/P" remote add o https://github.com/PlummersSoftwareLLC/Primes
git -C "$W/P" fetch -q --depth 1 o "$BLOOD_PR"; mkdir "$W/blood-src"
git -C "$W/P" archive FETCH_HEAD PrimeBlood/solution_1 | tar -x -C "$W/blood-src"
git -C "$W/P" sparse-checkout set PrimeCPP/solution_1 >/dev/null 2>&1
git -C "$W/P" fetch -q --depth 1 o HEAD; CPP_REV=$(git -C "$W/P" rev-parse FETCH_HEAD); git -C "$W/P" checkout -q FETCH_HEAD
"$CXX" -march=native -mtune=native -Ofast -std=c++17 "$W/P/PrimeCPP/solution_1/PrimeCPP.cpp" -o "$W/cpp"   # their Dockerfile line

mkdir "$W/blood"
curl -fsSL -o "$W/blood.tgz" https://github.com/anomalyco/blood/releases/download/v0.0.26/blood-0.0.26-linux-arm64.tar.gz
tar -xzf "$W/blood.tgz" -C "$W/blood"; BLOOD=$(find "$W/blood" -type f -name blood -perm -u+x | head -1)
(cd "$W/blood-src/PrimeBlood/solution_1" && "$BLOOD" build --release -o "$W/primeblood" >/dev/null)

echo "date_utc $(date -u +%FT%TZ)  core $CORE  load $(cut -d' ' -f1-3 /proc/loadavg)"
echo "omega 2.1.3 | blood $("$BLOOD" --version) entry ${BLOOD_PR:0:8} | $("$CXX" --version | head -1) | Primes ${CPP_REV:0:8}"
: > "$W/out"
for r in $(seq "$ROUNDS"); do
  taskset -c "$CORE" "$W/omega" --limit 1000000 --min-seconds 5 2>/dev/null >> "$W/out"
  taskset -c "$CORE" "$W/omega_fast" --limit 1000000 --min-seconds 5 2>/dev/null >> "$W/out"
  taskset -c "$CORE" "$W/cpp" 2>/dev/null | grep -E ';[0-9]+;[0-9.]+;1;' >> "$W/out"
  taskset -c "$CORE" "$W/primeblood" 2>/dev/null >> "$W/out"
done
cat "$W/out"
echo; echo "median passes per second (name, labels):"
awk -F';' '{printf "%s\t%s\t%.0f\n", $1, $5, $2/$3}' "$W/out" | sort -t$'\t' -k1,2 -k3n |
  awk -F'\t' '{k=$1"  "$2; n[k]++; v[k,n[k]]=$3} END {for (k in n) printf "%8d  %s\n", v[k,int((n[k]+1)/2)], k}' | sort -rn
