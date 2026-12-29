#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
#
# Rerun EVERY past Omega compiler through the crucible programs.
#     bash scripts/history.sh /path/to/omega-mv
# Takes each distinct compiler ever committed (seed/out/omc), oldest first, and
# appends its numbers to CHONGUS_HISTORY.tsv. Safe to stop and start again.
set -u
export LC_ALL=C
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
REPO="${1:?path to an omega-mv checkout}"
case "$(uname -m)" in x86_64) BIN=seed/out/omc-x86_64 ;; *) BIN=seed/out/omc ;; esac
MACHINE="${CHONGUS_MACHINE:-$(uname -m)-$(getconf _NPROCESSORS_ONLN)cpu}"
H="$ROOT/CHONGUS_HISTORY.tsv"; touch "$H"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

git -C "$REPO" log origin/main --reverse --format='%H %cI' -- "$BIN" > "$T/commits"
: > "$T/list"; declare -A seen
while read -r c when; do
  blob=$(git -C "$REPO" rev-parse -q --verify "$c:$BIN") || continue
  [ -n "${seen[$blob]:-}" ] && continue
  seen[$blob]=1; echo "$c $(date -u -d "$when" +%FT%TZ) $blob" >> "$T/list"
done < "$T/commits"
total=$(wc -l < "$T/list"); echo "distinct builds: $total"

get(){ git -C "$REPO" cat-file blob "$1" > "$T/omc" && chmod 755 "$T/omc"; }

# the newest build must pass first, or the measuring itself is wrong
read -r c when blob < <(tail -1 "$T/list")
get "$blob"
b=$(bash "$ROOT/scripts/measure.sh" "$T/omc" "$when" "${c:0:10}" "$MACHINE" | awk -F'\t' '$5=="broken-programs"{print $6}')
[ "${b:-99}" -le 3 ] || { echo "STOP: newest build fails $b programs, fix the measuring first"; exit 1; }
echo "newest build: $b broken programs"

i=0
while read -r c when blob; do
  i=$((i+1)); get "$blob" || continue
  sha=$(sha256sum "$T/omc" | cut -c1-16)
  if awk -F'\t' -v s="$sha" -v m="$MACHINE" '$3==m && $4==s && $5=="broken-programs"{f=1} END{exit !f}' "$H"; then continue; fi
  bash "$ROOT/scripts/measure.sh" "$T/omc" "$when" "${c:0:10}" "$MACHINE" >> "$H" 2>>"$ROOT/history-broken.log"
  echo "$i/$total ${c:0:10} $when"
done < "$T/list"
mkdir -p "$ROOT/charts"; sh "$ROOT/scripts/control.sh" "$H" "$ROOT/charts"
echo "HISTORY DONE"
