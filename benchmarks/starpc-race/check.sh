#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton
#
# Checks the Omega side alone: no starpc, no network. Needs Linux, python3 and omc.
#   bash check.sh              OMC=path/to/omc
# The every-type check also needs Google's protobuf package for python3; without it that one is NOT_RUN.
set -euo pipefail
cd "$(dirname "$0")"
T="$(mktemp -d)"; PID=""
stop() { if [ -n "$PID" ]; then kill "$PID" 2>/dev/null || true; wait "$PID" 2>/dev/null || true; PID=""; fi; }
trap 'stop; rm -rf "$T"' EXIT
start() { "$@" > "$T/log" 2>&1 & PID=$!; for _ in $(seq 100); do ADDR="$(awk '/^LISTENING /{print $2; exit}' "$T/log")"; [ -n "$ADDR" ] && return 0; sleep 0.05; done; echo "FAIL: $1 did not start"; exit 1; }

bash build.sh "$T"
case "$(uname -m)" in x86_64) t=x86linux ;; *) t=a64linux ;; esac
O="${OMC:-}"; if [ -z "$O" ]; then for o in ../../seed/out/omc ../../../omega-mv/seed/out/omc "$(command -v omc || true)"; do [ -n "$o" ] && [ -x "$o" ] && { O="$o"; break; }; done; fi

start "$T/omega-shop"
python3 -I tests/wire_check.py omega "$ADDR"
cp -r tests/wire "$T/wire"; printf 'X' | dd of="$T/wire/getitem.want" bs=1 seek=20 conv=notrunc status=none
if python3 -I tests/wire_check.py omega "$ADDR" "$T/wire" > /dev/null; then echo "FAIL: a wrong expected byte was not noticed"; exit 1; fi
echo "PASS a changed expected byte is caught"
"$T/omega-shop-client" "$ADDR" > "$T/client"; [ "$(grep -c '^REFUSED ' "$T/client")" = 6 ]
echo "PASS Omega client against Omega server, 6 bad requests refused"
python3 -I tests/late_end.py "$ADDR" 2000
stop

start "$T/omega-shop" 0 1
python3 -I tests/wire_check.py omega "$ADDR" > /dev/null; echo "PASS one worker"
python3 -I tests/late_end.py "$ADDR" 2000
stop

# Memory that all workers share, with its spin lock. Without the lock the same check must fail.
"$T/omega-proto" server < tests/together/tally.proto > "$T/tally.server.om"
sed 's/^    hold$//; s/^    let_go$//' tests/together/tally_server.om > "$T/nolock.om"
omc() { cat src/wire.om "$T/tally.server.om" "$1" src/serve.om | "$O" --target "$t" --out "$2"; chmod 755 "$2"; }
omc tests/together/tally_server.om "$T/tally"; omc "$T/nolock.om" "$T/nolock"
start "$T/tally" 0 4; python3 -I tests/together/check.py "$ADDR" 4; stop
if [ "$(nproc)" -gt 1 ]; then
  start "$T/nolock" 0 4
  if python3 -I tests/together/check.py "$ADDR" 4 > /dev/null; then echo "FAIL: a missing lock was not noticed"; exit 1; fi
  echo "PASS a missing lock is caught"; stop
fi

ulimit -n 4096 2>/dev/null || true
start "$T/omega-echo"
python3 -I tests/hostile.py "$ADDR"
stop

if python3 -c 'import google.protobuf' 2>/dev/null; then
  cp tests/types/*.py "$T/"; (cd "$T" && python3 gen.py)
  "$T/omega-proto" server < "$T/all.proto" > "$T/all.server.om"
  cat src/wire.om "$T/all.server.om" "$T/copy.om" src/serve.om | "$O" --target $t --out "$T/omega-copy"; chmod 755 "$T/omega-copy"
  start "$T/omega-copy"
  python3 "$T/check.py" "$ADDR" "${CASES:-1000}"
  stop
else
  echo "NOT_RUN every protobuf type: python3 has no protobuf package"
fi
echo "STARPC_CHECK PASS"
