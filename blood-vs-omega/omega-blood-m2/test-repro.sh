#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
# Proves that repro.sh passes the named Omega releases and fails everything else. Linux arm64.
#   sh blood-vs-omega/omega-blood-m2/test-repro.sh        about 20 seconds
# Set BLOOD_CPP_DIR to an existing blood.cpp checkout at the pinned commit to skip the clone.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
[ "$(uname -s) $(uname -m)" = "Linux aarch64" ] || { echo "NOT_RUN: Linux arm64 only"; exit 3; }

if [ -z "${BLOOD_CPP_DIR:-}" ]; then
    git clone --quiet https://github.com/Heman10x-NGU/blood.cpp.git "$T/blood.cpp"
    git -C "$T/blood.cpp" checkout --quiet b725c792a00561ce2406c39f865bef27572a77e1
    BLOOD_CPP_DIR="$T/blood.cpp"
fi
export BLOOD_CPP_DIR
for v in 2.1.3 2.1.4; do
    curl -fsSL --retry 3 -o "$T/omc-$v" "https://github.com/drakestapleton/omega-mv/releases/download/v$v/omc"
    want=$(awk -F'\t' -v v="$v" '$1 == v && $2 == "linux-arm64" {print $3}' "$here/RELEASES.tsv")
    [ "$(sha256sum "$T/omc-$v" | cut -d' ' -f1)" = "$want" ] || { echo "FAIL: omc $v is not the published file"; exit 1; }
    chmod 755 "$T/omc-$v"
done

n=0; bad=0
# expect pass|"text of the failure" NAME omc [script folder]
expect() {
    n=$((n + 1)); rc=0
    sh "${4:-$here}/repro.sh" --omc "$3" > "$T/log" 2>&1 || rc=$?
    if [ "$1" = pass ]; then
        if [ $rc = 0 ] && grep -q '^OMEGA_BLOOD_REPRO PASS' "$T/log"; then echo "ok    $2: passes"; return; fi
    elif [ $rc != 0 ] && grep -qF -- "$1" "$T/log" && ! grep -q '^OMEGA_BLOOD_REPRO PASS' "$T/log"; then
        echo "ok    $2: refused ($1)"; return
    fi
    echo "WRONG $2: exit $rc"; tail -3 "$T/log"; bad=$((bad + 1))
}
# wrap NAME omc 'commands on "$out" after the build'
wrap() {
    printf '%s\n' '#!/bin/sh' "\"$2\" \"\$@\" || exit \$?" \
        'while [ $# -gt 1 ]; do [ "$1" = --out ] && out=$2; shift; done' "$3" > "$T/$1"
    chmod 755 "$T/$1"
}
# table NAME 'sed program': a copy of this folder with its release table changed
table() { cp -r "$here" "$T/$1"; sed "$2" "$here/RELEASES.tsv" > "$T/$1/RELEASES.tsv"; }

A=$(awk -F'\t' '$1 == "2.1.3" {print $5; exit}' "$here/RELEASES.tsv"); B=$(awk -F'\t' '$1 == "2.1.4" {print $5; exit}' "$here/RELEASES.tsv")
[ -n "$A" ] && [ -n "$B" ] && [ "$A" != "$B" ] || { echo "FAIL: the two releases need two different files"; exit 1; }

expect pass "Omega 2.1.3" "$T/omc-2.1.3"
expect pass "Omega 2.1.4" "$T/omc-2.1.4"
wrap flip "$T/omc-2.1.3" 'printf "\001" | dd of="$out" bs=1 seek=200000 conv=notrunc 2>/dev/null'
expect "binary SHA-256" "one byte changed in the output" "$T/flip"
wrap longer "$T/omc-2.1.3" 'printf "\000" >> "$out"'
expect "binary size" "one byte more" "$T/longer"
wrap random "$T/omc-2.1.3" 'date +%N >> "$out"'
expect "two builds of the same sources differ" "a different file each time" "$T/random"
wrap unnamed "$T/omc-2.1.4" ''
expect "binary SHA-256" "a compiler that is not named, making the 2.1.4 file" "$T/unnamed"
table swapped "s/$A/x/; s/$B/$A/; s/x\$/$B/"
expect "binary SHA-256" "2.1.3 held to the 2.1.4 file" "$T/omc-2.1.3" "$T/swapped"
expect "binary SHA-256" "2.1.4 held to the 2.1.3 file" "$T/omc-2.1.4" "$T/swapped"
table unlisted '/^2.1.4/d'
expect "binary SHA-256" "2.1.4 before it is named" "$T/omc-2.1.4" "$T/unlisted"
cp -r "$here" "$T/none"; rm "$T/none/RELEASES.tsv"
expect "missing" "no release table" "$T/omc-2.1.3" "$T/none"
echo "$((n - bad)) of $n as expected"
[ $bad = 0 ]
