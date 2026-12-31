---
name: omega-language
description: Reference for the Omega (.om) language and the compiler binary that printed this file.
license: MIT
---
<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (c) 2026 Drake Stapleton -->
# Omega Language Reference

This file describes the Omega (`.om`) language and the compiler binary (`omc`) that printed it.
A tutorial on how to use Omega is optional and depends on the human's preference.

## Compiler identity and cache keys

The SHA-256 of this executable identifies its `--agent` output (for example via
`sha256sum /path/to/omc` on Linux or `shasum -a 256 /path/to/omc` on macOS).
Different compiler builds have different executable digests. The
`diagnostic_source_sha256` field in `--agent` identifies only the diagnostic
core and matches `compiler_source_sha256` in `omc-diag 2` records, not the
whole executable.

## Minimal program and bundled examples

`omc --agent example` prints the bundled `hello.om` program. It declares
read-only text, enters `fn main to int`, and compares the number of bytes
written with the length of the text (returning 1 on a short write). When
compiled for the host target and executed, `hello.om` prints `Hello Humanity`
followed by a newline and exits 0.

Host targets for native executables:

```sh
case "$(uname -s)-$(uname -m)" in
  Linux-aarch64) target=a64linux ;;
  Linux-x86_64) target=x86linux ;;
  Darwin-arm64) target=a64macos ;;
  *) exit 1 ;;
esac
omc --agent example > hello.om || exit 1
OMC_DIAGNOSTICS=2 omc --target "$target" --out hello < hello.om || exit 1
chmod +x hello && ./hello
```

`omc --agent examples` lists all bundled files. `omc --agent example FILE`
prints a named file such as `arrays.om`, `arrays.expect`, or `arrays.stdout`
(an absent `.stdout` fixture indicates empty output). Compile exit status and
program exit status are separate, and `.stderr` fixtures correspond to the
unmodified Linux ARM64 input. Bundled examples include `functions.om`,
`loops.om`, `om2_tour.om`, `err07_type_mismatch.om` (compile-time refusal), and
`trap3_bounds.om` (run-time bounds trap).

## Omega language summary

- One statement per line. Comments start with `note`. Declarations (`text`, `const`, `global`, `struct`) precede functions. Functions, conditionals, and loops close with `end`.
- Functions use `fn NAME PARAM TYPE ... to RETURN_TYPE` (for example `fn twice x int to int`, body `ret mul x 2`, closing `end`), called as `y = twice 21`. A function returning a value returns on every reachable path.
- Operations use prefix notation: `mul add x 1 2` doubles `x + 1`. `rem` computes remainder. Comparisons are `eq`, `ne`, `lt`, `le`, `gt`, `ge`. Both operands of `and` and `or` are evaluated.
- Types are explicit (for example `x = int 5` or `n = ulong 0`). There are no implicit conversions; explicit conversions use type words (`uchar`, `ushort`, `uint`, `ulong`, `byte`, `short`, `int`, `long`). Signed overflow, out-of-range conversions, and division by zero trap.
- Local arrays are allocated in the function's outer block with `a = new uchar 4096 0` (or declared at top level with `global buf uchar 4096`). Elements are accessed with `get a i` and `put a i v`. `for i ulong len a` iterates over indices up to `len a`. Out-of-bounds indices trap 3 (exit 103); guarding `get a i` with a separate outer `if lt i len a` avoids trapping when the index can reach or exceed `len a`.
- Standard input is read with `n = read 0 buf 0 len buf` (returns `long`: `> 0` byte count, `0` on EOF, `< 0` negative errno). Standard output is written with `w = write 1 buf 0 count` (`count` is `ulong`, returns `long`).
- `while COND bound N` caps iterations at `N` (up to `9223372036854775807`, or a variable/const bound). Without `bound`, a `while` loop or dynamic `for` loop traps 4 (exit 104) after 1000000 passes; a `for` with a literal count is unguarded unless `bound N` is specified.
- Array parameters use `a view uchar *` (read-only) or `a edit uchar *` (writable), passed as `view a` or `edit a` (a `text` declaration can be passed directly to a `view uchar *` parameter).
- Profile `om2` is selected by placing `om2` on the first non-comment line. Native contracts in OM-2 use `requires` and `ensures` at function entry and `invariant` at loop entry (traps 9 and 10).
- Command-line arguments are queried with `argcnt`, `argread i buf 0 len buf` (returns `long` length), and in OM-2 `argview i` (zero-copy `view uchar *`). Missing arguments trap 3 (exit 103).
- `--mode omi` selects infix input; compact syntax lives inside an explicit `short` block.
- Prepending a `check` line to plain prefix input on stdin requests `omega-diag` output instead of emitting a binary.

## Diagnostics, traps, and error lookup

Compiler diagnostics are written to stderr and exit status is returned by the
process; successful compilation can write binary bytes to stdout when `--out`
is omitted. With `OMC_DIAGNOSTICS=2`, an `omc-diag 2` record reports the line,
byte span, numeric code, and failure site (`D<N>`). `omc --agent explain 11`
describes compiler error 11, and `omc --agent explain D245` describes site
`D245` in this build.

Site lookup includes the static code, meaning, cause, fix, example, and
citations when all paths at that site use one code. When `code` is `null` or
differs from the emitted code, the numeric code comes from the `omc-diag 2`
record; the site reason is the compiler's registered label for that site.

Stderr prefixes distinguish compiler diagnostics (`omc:`) from backend
diagnostics (`irwasm:`). Backend codes are queried with their prefix, such as
`omc --agent explain irwasm:20`; the same numeric value can have a different
meaning under `omc:`. `omc --agent errors` prints the complete catalog in JSON
Lines format. CLI usage errors also exit 2 without emitting an `omc:` source
diagnostic record. Native programs return their own exit status modulo 256,
while run-time traps 1..14 exit `100 + N` (queried with `omc --agent explain
103` or `omc --agent explain trap:3`). Explicit `trap N` exits `100 + N`
(including 108 and 111 through 114).

## Compiler query commands

- `omc --agent`: compact JSON metadata with working example, host targets, supported target/mode spellings, executable SHA-256 identity note, and query command list.
- `omc --agent lookup WORD`: JSON with keyword scope, table, category, profile, syntax form, arity, argument types, return type, summary, working example, source citations, spec excerpts, and topic IDs. Accepts keywords, named conceptual topics (such as `contracts`, `loops`, `traps`), or case-insensitive substring search; unknown queries exit 2.
- `omc --agent errors`: complete catalog of compiler errors (`1..30`), native traps (`101..114`), and backend errors (`irwasm:20..28`) in JSON Lines format.
- `omc --agent explain CODE_OR_SITE`: JSON with meaning, fix, cause, working example, and citations for compiler codes (`1..30`), trap exits (`101..114` or `trap:1..14`), backend codes (`irwasm:20..28`), or failure sites (`D245`).
- `omc --agent topics` and `omc --agent topic ID`: numbered spec sections (such as `9.4` for arrays or `9.9` for floats) and named conceptual topics (such as `contracts`, `targets`, `modes`, `diagnostics`, `cache_binding`).
- `omc --agent examples` and `omc --agent example [FILE]`: bundled programs and fixtures as raw bytes (`hello.om` by default).
- `omc --agent spec`: complete bundled Omegese reference (`OMEGESE.md`; section 9 covers the seeded compiler).
- `omc --help`, `omc --print-langs`, `omc --print-chips`, `omc --build-app list`: CLI flags, frontend descriptors, chip data, and embedded tools.
