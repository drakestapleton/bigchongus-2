#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
# Build one Prime Drag Race entry, or test them all.
#   bash build.sh wheel30 OUT        entries: base fast faithful wheel30 wheel_faithful
#   bash build.sh test               answers, labels and memory of all five
# OMC=path/to/omc picks the compiler. VEC=16 or 32 picks the vectors of wheel_faithful; without it, 32 with AVX2, else 16.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); OMC=${OMC:-omc}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
VEC=${VEC:-$(if [ "$(uname -m)" = x86_64 ] && grep -qw avx2 /proc/cpuinfo; then echo 32; else echo 16; fi)}
strip2() { sed '/^om2$/d' "$1"; }
# omc wants texts and structs before the code that uses them, and keeps the first globals in registers,
# so the entry's labels, structs and hot buffers go right after om2
build() { # entry out main
  case $1 in
    faithful) first='^text pr_t_|^struct |^global heap ' ;;
    wheel30) first='^text pr_t_|^global (cpu_comp|wh_pat) ' ;;
    wheel_faithful) first= ;;
    base|fast) first='^text pr_t_' ;;
    *) echo "unknown entry: $1" >&2; exit 64 ;;
  esac
  if [ $1 = wheel_faithful ]; then
    # the whole entry goes before the shared globals: they would take registers its loops need. Structs come first.
    (echo om2; grep -hE '^struct ' "$here/prime_race_impl.om"; sed -e "/^global heap /r $here/heap.om" -e "/^global heap /r $here/cpu_wheel_v$VEC.om" "$here/cpu_$1.om"
     grep -vE '^om2$|^struct ' "$here/prime_race_impl.om"; strip2 "$3") > "$W/all.om"
  else
    grep -E "$first" "$here/cpu_$1.om" > "$W/first"
    (sed "/^om2\$/r $W/first" "$here/prime_race_impl.om"; [ $1 != faithful ] || cat "$here/heap.om"; strip2 "$here/cpu_$1.om" | grep -vE "$first"; strip2 "$3") > "$W/all.om"
  fi
  "$OMC" < "$W/all.om" > "$W/bin"; chmod +x "$W/bin"; mv "$W/bin" "$2"
}
[ "${1:-}" = test ] || { [ $# = 2 ] || { sed -n '4,7p' "$0"; exit 64; }; build "$1" "$2" "$here/cpu_base_main.om"; exit; }

# The label each entry must print, written here a second time so a wrong label in an entry is caught.
while read -r e name algo faith; do
  sed "s/aien-cpu-c-base/$name/; s/algorithm=base,faithful=no/algorithm=$algo,faithful=$faith/" "$here/tests/prime_race_host_test.om" > "$W/test.om"
  build "$e" "$W/t_$e" "$W/test.om"; echo "== $e: $algo, faithful=$faith"; "$W/t_$e"
done <<'EOF'
base aien-cpu-c-base base no
fast aien-cpu-omega-fast other no
faithful aien-cpu-faithful base yes
wheel30 aien-cpu-wheel30 wheel no
wheel_faithful aien-cpu-wheel-faithful wheel yes
EOF
for e in faithful wheel_faithful; do
  build $e "$W/two" "$here/tests/${e}_two_sieves.om"
  r=0; "$W/two" || r=$?
  [ $r = 42 ] || { echo "$e, two live sieves: FAIL at check $r"; exit 1; }
  echo "$e, two live sieves in fresh memory: PASS"
done
