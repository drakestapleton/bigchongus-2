#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton
#
# Omega against starpc's own languages: downloads starpc at the commit we tested, builds the same Shop service
# with each language's starpc library, checks every reply byte, runs every client against every server, then races.
#   bash vs-starpc.sh
# Settings: LANGS="go rust ts cpp python blood"  ROUNDS=5  SECONDS_EACH=0.4  SERVER_CPUS=0  LOAD_CPUS=1-3
#           WORK=dir (kept if you set it)  OUT=dir for results  OMC=path/to/omc  RACE=0 (checks only)
# A language whose tools are missing or whose build fails is NOT_RUN, with its log. Needs Linux, git, gcc, python3.
# The builds download each language's packages (Go, crates.io, npm, PyPI), as starpc's own do.
set -uo pipefail
cd "$(dirname "$0")"; HERE="$PWD"
PIN=3c2f9e66e5a1b7d55bb35d617047e0323af12f99
LANGS="${LANGS:-go rust ts cpp python blood}"; ROUNDS="${ROUNDS:-5}"; EACH="${SECONDS_EACH:-0.4}"
SERVER_CPUS="${SERVER_CPUS:-0}"; LOAD_CPUS="${LOAD_CPUS:-1-3}"
if [ -z "${WORK:-}" ]; then WORK="$(mktemp -d)"; trap 'chmod -R u+w "$WORK"; rm -rf "$WORK"' EXIT; fi
mkdir -p "$WORK"; WORK="$(cd "$WORK" && pwd)"; OUT="${OUT:-$WORK/results}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
R="$WORK/starpc"; B="$WORK/bin"; mkdir -p "$B"

bash build.sh "$B" || exit 2
gcc -O2 -pthread -o "$B/load" tests/load.c || exit 2
if [ ! -d "$R/.git" ]; then git clone -q https://github.com/aperturerobotics/starpc "$R" || exit 2; fi
if [ ! -f "$R/.shop-added" ]; then
  git -C "$R" checkout -q "$PIN" && git -C "$R" apply "$HERE/starpc/register-targets.patch" || exit 2
  cp -r starpc/shop starpc/blood "$R/" && cp shop/shop.proto "$R/shop/" && touch "$R/.shop-added"
fi

build_go()     { go build -mod=mod -o "$B/go-server" ./shop/go-server && go build -mod=mod -o "$B/go-client" ./shop/go-client; }
build_rust()   { cargo build --release -p shop-example; }
build_ts()     { if command -v bun >/dev/null; then bun install --frozen-lockfile --ignore-scripts; else npm install --ignore-scripts --no-audit --no-fund; fi && go mod vendor && bash shop/ts/build.sh; }
build_cpp()    { go mod vendor && cmake -S . -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build --target shop-server shop-client --parallel "$(getconf _NPROCESSORS_ONLN)"; }
build_python() { uv sync --frozen --no-dev; }
build_blood()  { cd blood && "${BLOOD:-blood}" pkg fetch && "${BLOOD:-blood}" build shop_tcp --release -o "$B/blood-shop"; }
needs()        { case "$1" in go) echo go ;; rust) echo cargo ;; ts) echo node go ;; cpp) echo go cmake g++ ;; python) echo uv ;; blood) echo "${BLOOD:-blood}" ;; esac; }
commands()     { case "$1" in
  go)     printf 'go\t%s\t%s\n' "$B/go-server" "$B/go-client" ;;
  rust)   printf 'rust\t%s\t%s\n' "$R/target/release/shop-server" "$R/target/release/shop-client" ;;
  ts)     printf 'ts\tnode %s\tnode %s\n' "$R/shop/bin/ts-server.mjs" "$R/shop/bin/ts-client.mjs" ;;
  cpp)    printf 'cpp\t%s\t%s\n' "$R/build/shop-server" "$R/build/shop-client" ;;
  python) printf 'python\t%s %s\t%s %s\n' "$R/.venv/bin/python" "$R/shop/python/server.py" "$R/.venv/bin/python" "$R/shop/python/client.py" ;;
  blood)  printf 'blood\t%s\t%s client\n' "$B/blood-shop" "$B/blood-shop" ;; esac; }

printf 'omega\t%s\t%s\n' "$B/omega-shop" "$B/omega-shop-client" > "$OUT/commands.tsv"
for l in $LANGS; do
  miss=""; for t in $(needs "$l"); do command -v "$t" >/dev/null || miss="$miss $t"; done
  if [ -n "$miss" ]; then echo "NOT_RUN $l: needs$miss"; continue; fi
  if (cd "$R" && "build_$l") > "$OUT/build-$l.log" 2>&1; then echo "BUILT $l"; commands "$l" >> "$OUT/commands.tsv"
  else echo "NOT_RUN $l: build failed, see build-$l.log"; [ "$OUT" = "$WORK/results" ] && tail -n 5 "$OUT/build-$l.log"; fi
done

rc=0
while IFS=$'\t' read -r name server _; do
  $server > "$OUT/server.log" 2>&1 & pid=$!
  addr=""; for _ in $(seq 300); do addr="$(awk '/^LISTENING /{print $2; exit}' "$OUT/server.log")"; [ -n "$addr" ] && break; sleep 0.1; done
  if python3 -I tests/wire_check.py "$name" "$addr" > "$OUT/wire-$name.txt"; then echo "PASS $name: every reply byte matches"; else echo "FAIL $name bytes"; cat "$OUT/wire-$name.txt"; rc=1; fi
  kill "$pid"; wait "$pid" 2>/dev/null
done < "$OUT/commands.tsv"
bash tests/pairs.sh "$OUT/commands.tsv" > "$OUT/pairs.txt" || rc=1
grep -E '^FAIL|^pairs' "$OUT/pairs.txt"
[ "${RACE:-1}" = 1 ] || exit $rc

# On more than one server cpu, Omega also races as one process per cpu ("omega-procs"). Those processes share no memory.
cpus="$(taskset -c "$SERVER_CPUS" nproc)"
cp "$OUT/commands.tsv" "$OUT/race-commands.tsv"
[ "$cpus" -gt 1 ] && printf 'omega-procs\t%s 0 %s\t-\n' "$B/omega-shop" "$cpus" >> "$OUT/race-commands.tsv"
echo "racing: $ROUNDS rounds, server on cpu $SERVER_CPUS, load on cpu $LOAD_CPUS"
rm -f "$OUT/race.tsv"
for r in $(seq 0 $((ROUNDS - 1))); do python3 tests/race.py "$OUT/race-commands.tsv" "$OUT/race.tsv" "$r" "$SERVER_CPUS" "$LOAD_CPUS" "$EACH" "$B/load" || exit 1; done
python3 tests/sum.py "$OUT/race.tsv" | tee "$OUT/race.txt"
exit $rc
