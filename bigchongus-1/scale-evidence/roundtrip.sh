#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Called by scale.py in a fresh work directory. No large temporary files.
set -euo pipefail
generator=$1
n=$2
codec=$3
case "$codec" in
  zstd) pack=(zstd -q -1 --single-thread -c); unpack=(zstd -q -d -c) ;;
  gzip) pack=(gzip -1 -n -c); unpack=(gzip -d -c) ;;
  xz) pack=(xz -1 -T1 -c); unpack=(xz -d -c) ;;
  bzip2) pack=(bzip2 -1 -c); unpack=(bzip2 -d -c) ;;
  *) exit 64 ;;
esac
command -v "$codec" >/dev/null || { echo "Install $codec first" >&2; exit 1; }
if command -v sha256sum >/dev/null; then sha=(sha256sum); else sha=(shasum -a 256); fi
"$codec" --version >version 2>&1
pipes=$(mktemp -d ./pipes.XXXXXXXX)
trap 'rm -r -- "$pipes"' EXIT
mkfifo "$pipes"/{src-hash,src-lines,packed-size,restored-hash,restored-lines}
"${sha[@]}" <"$pipes/src-hash" >source.sha256 & a=$!
wc -l -c <"$pipes/src-lines" >source.count & b=$!
wc -c <"$pipes/packed-size" >compressed.bytes & c=$!
"${sha[@]}" <"$pipes/restored-hash" >restored.sha256 & d=$!
wc -l -c <"$pipes/restored-lines" >restored.count & e=$!
"$generator" "$n" | tee "$pipes/src-hash" "$pipes/src-lines" |
  "${pack[@]}" | tee "$pipes/packed-size" |
  "${unpack[@]}" | tee "$pipes/restored-hash" >"$pipes/restored-lines"
for pid in "$a" "$b" "$c" "$d" "$e"; do wait "$pid"; done
cmp source.sha256 restored.sha256
cmp source.count restored.count
read -r actual bytes <source.count
test "$actual" = "$n"
