#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Drake Stapleton <drake@aienos.com>
#
# Control charts (individuals and moving range) from an append-only history.
#     sh scripts/control.sh HISTORY.tsv OUTDIR
# History columns: utc  commit  machine  omc_sha256  metric  value   (lower is better)
# One chart per machine and metric. The newest point is judged against limits
# made only from the 25 points before it (so old gains do not widen them):
#     centre = mean of past points
#     limits = centre +/- 2.66 * mean moving range
# SLOWER / FASTER  newest point is outside the limits
# DRIFT            last 8 points are all on one side of the centre
# Fewer than 8 past points: limits are marked provisional. Never fails a run.
set -eu
export LC_ALL=C
HIST="$1"; OUT="$2"; mkdir -p "$OUT"
awk -F'\t' -v out="$OUT" '
  /^#/ || NF < 6 { next }
  { k = $3 "|" $5; if (!(k in n)) order[++m] = k; i = ++n[k]; v[k, i] = $6 + 0; when[k, i] = $1 }
  function y(x) { return 190 - (x - lo) / (hi - lo) * 160 }
  function x(i, c) { return 60 + (c > 1 ? (i - 1) * 600 / (c - 1) : 300) }
  function line(val, color, dash, label) {
    printf "<line x1=\"60\" x2=\"660\" y1=\"%.1f\" y2=\"%.1f\" stroke=\"%s\" stroke-dasharray=\"%s\"/>\n", y(val), y(val), color, dash > f
    printf "<text x=\"665\" y=\"%.1f\" fill=\"%s\">%s %.2f</text>\n", y(val) + 4, color, label, val > f
  }
  END {
    printf "%-44s %4s %10s %10s %10s %10s  %s\n", "machine | metric", "n", "newest", "centre", "low", "high", "signal"
    for (j = 1; j <= m; j++) {
      k = order[j]; c = n[k]; last = v[k, c]; past = c - 1
      f = out "/" k ".svg"; gsub(/[^A-Za-z0-9._\/-]/, "_", f)
      sum = 0; mr = 0; first = past > 25 ? past - 24 : 1
      for (i = first; i <= past; i++) { sum += v[k, i]; if (i > first) { d = v[k, i] - v[k, i-1]; mr += d < 0 ? -d : d } }
      if (past < 2) { printf "%-44s %4d %10.2f %10s %10s %10s  %s\n", k, c, last, "-", "-", "-", "BASELINE (need 2 past runs)"; continue }
      mean = sum / (past - first + 1); mr /= (past - first); u = mean + 2.66 * mr; l = mean - 2.66 * mr; if (l < 0) l = 0
      sig = "in control"
      if (last > u) sig = "SLOWER"; else if (last < l) sig = "FASTER"
      else if (c >= 8) { a = 0; b = 0; for (i = c - 7; i <= c; i++) { if (v[k, i] > mean) a++; if (v[k, i] < mean) b++ } if (a == 8 || b == 8) sig = "DRIFT" }
      if (past < 8) sig = sig " (provisional)"
      printf "%-44s %4d %10.2f %10.2f %10.2f %10.2f  %s\n", k, c, last, mean, l, u, sig
      lo = l; hi = u; for (i = 1; i <= c; i++) { if (v[k, i] < lo) lo = v[k, i]; if (v[k, i] > hi) hi = v[k, i] }
      pad = (hi - lo) * 0.1; if (pad == 0) pad = 1; lo -= pad; hi += pad
      printf "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 780 220\" font-family=\"monospace\" font-size=\"11\">\n<rect width=\"780\" height=\"220\" fill=\"white\"/>\n<text x=\"60\" y=\"18\" font-size=\"13\">%s : %s</text>\n", k, sig > f
      line(u, "#c00", "5 4", "high"); line(mean, "#555", "", "centre"); line(l, "#c00", "5 4", "low")
      printf "<polyline fill=\"none\" stroke=\"#06c\" points=\"" > f
      for (i = 1; i <= c; i++) printf "%.1f,%.1f ", x(i, c), y(v[k, i]) > f
      printf "\"/>\n" > f
      for (i = 1; i <= c; i++) printf "<circle cx=\"%.1f\" cy=\"%.1f\" r=\"3.5\" fill=\"%s\"><title>%s %.2f</title></circle>\n", x(i, c), y(v[k, i]), (v[k, i] > u || v[k, i] < l) ? "#c00" : "#06c", when[k, i], v[k, i] > f
      print "</svg>" > f; close(f)
    }
  }
' "$HIST" | tee "$OUT/control.txt"
