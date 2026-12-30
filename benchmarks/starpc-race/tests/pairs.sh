#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton
#
# Runs every Shop client against every Shop server.   pairs.sh COMMANDS
# COMMANDS has one line per language: name<TAB>server command<TAB>client command.
# A pair passes when the client exits 0 (every reply right, all 6 bad requests refused) and each refusal
# carries the text "no item <id>". starpc's C++ server cannot send that text and its C++ client drops it
# from unary calls, so those are held only to refusing.
set -uo pipefail
declare -A SERVER CLIENT; LANGS=()
while IFS=$'\t' read -r n s c; do LANGS+=("$n"); SERVER[$n]="$s"; CLIENT[$n]="$c"; done < "$1"
T="$(mktemp -d)"; PID=""
stop() { [ -n "$PID" ] || return 0; kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null; PID=""; }
trap 'stop; rm -rf "$T"' EXIT
passed=0; failed=0; omega=0
for server in "${LANGS[@]}"; do
  ${SERVER[$server]} > "$T/server" 2>&1 & PID=$!; addr=""
  for _ in $(seq 300); do addr=$(awk '/^LISTENING /{print $2; exit}' "$T/server"); [ -n "$addr" ] && break; sleep 0.1; done
  for client in "${LANGS[@]}"; do
    why=""; timeout -k 2 60 ${CLIENT[$client]} "$addr" > "$T/client" 2>&1 || why="client exit $?"
    refused=$(grep -c '^REFUSED ' "$T/client"); named=$(grep -cE '^REFUSED .*no item (0|10001)$' "$T/client")
    [ -z "$why" ] && [ "$refused" -ne 6 ] && why="$refused refusals, want 6"
    if [ -z "$why" ] && [ "$server" != cpp ]; then want=6; [ "$client" = cpp ] && want=3; [ "$named" -eq "$want" ] || why="$named refusals name the id, want $want"; fi
    kill -0 "$PID" 2>/dev/null || why="${why:+$why; }server died"
    if [ -z "$why" ]; then passed=$((passed + 1)); echo "PASS $server server, $client client"
    else failed=$((failed + 1)); echo "FAIL $server server, $client client: $why"; tail -n 3 "$T/client" | sed 's/^/    /'
      case "$server $client" in *omega*) omega=$((omega + 1)) ;; esac; fi
  done
  stop
done
echo "pairs: $passed passed, $failed failed, $omega of the failures involve Omega"
[ "$omega" -eq 0 ]
