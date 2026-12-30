#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton
#
# Builds the Omega side into OUT: omega-proto, omega-shop, omega-shop-client, omega-echo.
#   bash build.sh OUT          OMC=path/to/omc   TARGET=x86linux|a64linux (default: this machine)
set -euo pipefail
cd "$(dirname "$0")"
OUT="${1:?usage: build.sh OUT}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
OMC="${OMC:-}"
if [ -z "$OMC" ]; then
  for o in ../../seed/out/omc ../../../omega-mv/seed/out/omc "$(command -v omc || true)"; do [ -n "$o" ] && [ -x "$o" ] && { OMC="$o"; break; }; done
fi
[ -n "$OMC" ] || { echo "no omc: run sh seed/omega-from-seed.sh, or set OMC" >&2; exit 2; }
case "$(uname -m)" in x86_64) HOST=x86linux ;; aarch64) HOST=a64linux ;; *) HOST="" ;; esac
TARGET="${TARGET:-$HOST}"
omc() { local t="$1" o="$2"; shift 2; cat "$@" | "$OMC" --target "$t" --out "$OUT/$o"; chmod 755 "$OUT/$o"; }
# The generator runs here, so it is built for this machine.
omc "$HOST" omega-proto src/proto.om
"$OUT/omega-proto" server < shop/shop.proto > "$OUT/shop.server.om"
"$OUT/omega-proto" client < shop/shop.proto > "$OUT/shop.client.om"
"$OUT/omega-proto" server < echo/echo.proto > "$OUT/echo.server.om"
omc "$TARGET" omega-shop src/wire.om "$OUT/shop.server.om" shop/shop_server.om src/serve.om
omc "$TARGET" omega-shop-client src/wire.om "$OUT/shop.client.om" src/dial.om shop/shop_client.om
omc "$TARGET" omega-echo src/wire.om "$OUT/echo.server.om" echo/echo_server.om src/serve.om
echo "built for $TARGET: $(cd "$OUT" && stat -c '%n %s bytes' omega-proto omega-shop omega-shop-client omega-echo | tr '\n' ',' | sed 's/,$//;s/,/, /g')"
