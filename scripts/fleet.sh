#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
#
# Send BigChongus to every machine, run it there, bring the results back.
#     bash scripts/fleet.sh [machines.tsv]
# machines.tsv (yours, not committed): one machine per line, TAB separated
#     name    ssh-host        ("local" runs on this machine)
# It sends the committed code (git HEAD). Machines run at the same time.
# A machine that cannot be reached is NOT_RUN. Exit 1 if any machine FAILed.
set -u
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
LIST="${1:-$ROOT/machines.tsv}"
[ -f "$LIST" ] || { echo "no machine list at $LIST (see scripts/machines.example.tsv)" >&2; exit 2; }
OUT="${OUT:-$ROOT/chongus-results-fleet-$(date -u +%Y%m%dT%H%M%SZ)}"
mkdir -p "$OUT"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)" || exit 2
SSH="ssh -o BatchMode=yes -o ConnectTimeout=10"

one(){
  local name="$1" host="$2" dir rc
  if [ "$host" = local ]; then
    (cd "$ROOT" && OUT="$OUT/$name" CHONGUS_MACHINE="$name" bash chongus.sh) > "$OUT/$name.log" 2>&1; rc=$?
  else
    dir=$($SSH "$host" 'mktemp -d "$HOME/chongus.XXXXXX"' </dev/null 2>"$OUT/$name.log") || { echo "$name NOT_RUN cannot reach $host" > "$OUT/$name.status"; return; }
    git -C "$ROOT" archive HEAD | $SSH "$host" "tar -x -C '$dir'" 2>>"$OUT/$name.log" || { echo "$name NOT_RUN could not send the code" > "$OUT/$name.status"; return; }
    $SSH "$host" "cd '$dir' && CHONGUS_COMMIT=$COMMIT CHONGUS_MACHINE='$name' OUT='$dir/results' BIG='${BIG:-0}' bash chongus.sh" </dev/null >>"$OUT/$name.log" 2>&1; rc=$?
    mkdir -p "$OUT/$name"
    $SSH "$host" "tar -c -C '$dir/results' ." </dev/null 2>>"$OUT/$name.log" | tar -x -C "$OUT/$name" 2>>"$OUT/$name.log"
  fi
  if [ $rc = 0 ]; then echo "$name PASS" ; else echo "$name FAIL exit $rc, see $name.log"; fi > "$OUT/$name.status"
}

while IFS=$'\t' read -r name host; do
  case "$name" in ""|\#*) continue ;; esac
  [[ "$name" =~ ^[A-Za-z0-9._-]+$ && "$host" =~ ^[A-Za-z0-9._@-]+$ ]] || { echo "bad line in $LIST: $name" >&2; exit 2; }
  one "$name" "$host" &
done < "$LIST"
wait

echo; cat "$OUT"/*.status | tee "$OUT/fleet.txt"
for f in "$OUT"/*/control/control.txt; do [ -f "$f" ] && { echo; echo "== ${f#$OUT/}"; cat "$f"; }; done
echo "results: $OUT"
! grep -q " FAIL " "$OUT/fleet.txt"
