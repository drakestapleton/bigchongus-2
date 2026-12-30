#!/bin/bash
# Bundles the TypeScript server and client the way integration/cross-language/run.bash does.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
ESM_BANNER='import{fileURLToPath}from"node:url";import{dirname}from"node:path";import{createRequire as topLevelCreateRequire}from"node:module";const require=topLevelCreateRequire(import.meta.url);const __filename=fileURLToPath(import.meta.url);const __dirname=dirname(__filename);'
for role in server client; do
    "$REPO/node_modules/.bin/esbuild" "$REPO/shop/ts/$role.ts" \
        --bundle --platform=node --format=esm --log-level=warning \
        --banner:js="$ESM_BANNER" --outfile="$REPO/shop/bin/ts-$role.mjs"
done
