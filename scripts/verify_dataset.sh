#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Verify local or Hugging Face downloaded BigChongus 2 dataset files against pinned digests.
set -euo pipefail
export LC_ALL=C TZ=UTC

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DATA_DIR="${1:-$ROOT/data}"

hash_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

hash_stdin() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | awk '{print $1}'
  else
    shasum -a 256 | awk '{print $1}'
  fi
}

checked=0
for rung in 10k 100k 1m; do
  f="$DATA_DIR/${rung}.rs"
  if [[ -f "$f" ]]; then
    exp_sha="$(awk '{print $1}' "$ROOT/expected/${rung}.sha256")"
    got_sha="$(hash_file "$f")"
    if [[ "$got_sha" != "$exp_sha" ]]; then
      echo "FAIL ${rung}.rs: got $got_sha expected $exp_sha" >&2
      exit 1
    fi
    echo "OK   ${rung}.rs ($got_sha)"
    checked=$((checked + 1))
  fi
done

if [[ -f "$DATA_DIR/1b.rs.zst" ]]; then
  exp_zst="$(awk '{print $1}' "$ROOT/expected/1b.rs.zst.sha256" 2>/dev/null || true)"
  got_zst="$(hash_file "$DATA_DIR/1b.rs.zst")"
  if [[ -n "$exp_zst" && "$got_zst" != "$exp_zst" ]]; then
    echo "FAIL 1b.rs.zst compressed hash: got $got_zst expected $exp_zst" >&2
    exit 1
  fi
  echo "OK   1b.rs.zst compressed ($got_zst)"
  if [[ "${VERIFY_DECOMPRESSED:-0}" == "1" ]]; then
    exp_src="$(awk '{print $1}' "$ROOT/expected/source.sha256")"
    got_src="$(zstd -dcq < "$DATA_DIR/1b.rs.zst" | hash_stdin)"
    if [[ "$got_src" != "$exp_src" ]]; then
      echo "FAIL 1b.rs.zst decompressed stream: got $got_src expected $exp_src" >&2
      exit 1
    fi
    echo "OK   1b.rs.zst decompressed ($got_src)"
  fi
  checked=$((checked + 1))
fi

if [[ "$checked" -eq 0 ]]; then
  echo "No dataset files found under $DATA_DIR" >&2
  exit 2
fi
echo "Verified $checked dataset file(s) in $DATA_DIR."
