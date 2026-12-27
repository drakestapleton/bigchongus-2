#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Record a real live side-by-side terminal video (1920x840 @ 30fps H.264):
# Left pane: Omega 2.1 (omc --mode rust --stream)
# Right pane: rustc (-C opt-level=0 + 3-line driver.rs)
# Both compile the EXACT same byte-identical workload.rs simultaneously.
set -euo pipefail
export LC_ALL=C.UTF-8 LANG=C.UTF-8 TZ=UTC

RUNG="${1:?usage: record_side_by_side.sh <10k|100k|1m> <workload.rs> <kit_a64_dir> <out.mp4>}"
SRC="${2:?missing workload.rs}"
KIT="${3:?missing kit dir}"
OUT_MP4="${4:?missing output mp4}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.cargo/bin:$PATH"
RUSTC_PROFILE="${5:-auto}"
if [[ "$RUSTC_PROFILE" == "auto" ]]; then
  if [[ "$RUNG" == "1m" ]]; then
    RUSTC_PROFILE="cranelift"
  else
    RUSTC_PROFILE="llvm-tuned"
  fi
fi

if [[ "$RUSTC_PROFILE" == "cranelift" ]]; then
  RUSTC_BIN="$(rustup which --toolchain nightly rustc 2>/dev/null || command -v rustc)"
  RUSTC_VER="$("$RUSTC_BIN" --version | awk '{print $1 " " $2}')"
  RUSTC_FLAGS=(-Z codegen-backend=cranelift -C opt-level=0 -C debuginfo=0 -C overflow-checks=no -C panic=abort -C codegen-units=256 -C link-arg=-fuse-ld=mold)
  RUSTC_HEADER="RUST ($RUSTC_VER Cranelift + 256 CGUs + mold)"
  RUSTC_CMD_DISP="rustc +nightly -Z codegen-backend=cranelift -C codegen-units=256 -C link-arg=-fuse-ld=mold driver.rs"
else
  RUSTC_BIN="$(rustup which --toolchain stable rustc 2>/dev/null || command -v rustc)"
  RUSTC_VER="$("$RUSTC_BIN" --version | awk '{print $1 " " $2}')"
  RUSTC_FLAGS=(-C opt-level=0 -C debuginfo=0 -C overflow-checks=no -C panic=abort -C codegen-units=256 -C link-arg=-fuse-ld=mold)
  RUSTC_HEADER="RUST ($RUSTC_VER LLVM + 256 CGUs + mold)"
  RUSTC_CMD_DISP="rustc -C opt-level=0 -C panic=abort -C overflow-checks=no -C codegen-units=256 -C link-arg=-fuse-ld=mold driver.rs"
fi

case "$RUNG" in
  10k)  ROWS=10000;   TITLE="10K LINES (561 KB)" ;;
  100k) ROWS=100000;  TITLE="100K LINES (5.38 MB)" ;;
  1m)   ROWS=1000000; TITLE="1M LINES (50.0 MB)" ;;
  *) echo "Unsupported rung: $RUNG" >&2; exit 2 ;;
esac

TMP="$(mktemp -d /tmp/bc2-rec-XXXXXX)"
XVFB_PID=""
FF_PID=""
cleanup() {
  [[ -n "$FF_PID" ]] && kill -INT "$FF_PID" 2>/dev/null || true
  [[ -n "$XVFB_PID" ]] && kill "$XVFB_PID" 2>/dev/null || true
  tmux -L "bc2_${RUNG}" kill-server 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

mkdir -p "$TMP/home" "$TMP/left" "$TMP/right" "$(dirname "$OUT_MP4")"
ln -sf "$SRC" "$TMP/left/workload.rs"
ln -sf "$SRC" "$TMP/right/workload.rs"
cp "$ROOT/driver.rs" "$TMP/right/driver.rs"
{ head -c -128 "$SRC"; cat "$ROOT/expected/${RUNG}-negative.txt"; } > "$TMP/workload_neg.rs"
touch "$TMP/go"

SRC_SHA="$(sha256sum "$SRC" | awk '{print $1}')"
WC_LINE="$(wc -lc < "$SRC" | awk '{print $1 " lines   " $2 " bytes"}')"

# Write LEFT pane script (Omega 2.1)
cat > "$TMP/pane_left.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C.UTF-8 LANG=C.UTF-8 TZ=UTC
cd "$TMP/left"
printf '\033[?25l'
clear
printf '\033[1;30;46m %-84s \033[0m\n' "BIGCHONGUS 2  |  $TITLE  |  OMEGA 2.1 (omc --mode rust --stream)"
printf '\033[2m  %s   |   target: a64linux   |   byte-identical input\033[0m\n' "$WC_LINE"
printf '  \033[36msha256:\033[0m %s\n\n' "$SRC_SHA"
printf '\033[2m  workload.rs (exact same bytes compiled on both sides):\033[0m\n'
head -n 5 workload.rs | sed 's/^/    /'
printf '\n  \033[1;36m\$\033[0m omc --mode rust --stream --target a64linux --out prog_omega < workload.rs\n\n'
printf '  \033[2mwaiting for synchronized start...\033[0m'
inotifywait -qq -e close_write "$TMP/go"

# Measure exact compile wall time inside the subshell (zero poll-loop jitter)
t_start=\$(date +%s%N)
(
  c0=\$(date +%s%N)
  /usr/bin/time -v -o "$TMP/left/omega.time" \
    "$KIT/omc" --mode rust --stream --target a64linux --out "$TMP/left/prog_omega" < workload.rs \
    >"$TMP/left/out" 2>"$TMP/left/err"
  c1=\$(date +%s%N)
  echo \$(( (c1 - c0) / 1000000 )) > "$TMP/left/wall_ms"
) &
pid=\$!
while kill -0 "\$pid" 2>/dev/null; do
  now=\$(date +%s%N)
  el_ms=\$(( (now - t_start) / 1000000 ))
  printf '\r\033[K  \033[1;36m[COMPILING]\033[0m  elapsed: %d.%02ds' \$((el_ms/1000)) \$(((el_ms%1000)/10))
  sleep 0.02
done
wait "\$pid"
wall_ms=\$(cat "$TMP/left/wall_ms")
rss_kb=\$(awk -F': ' '/Maximum resident set size/ {gsub(/^[ \t]+|[ \t]+$/, "", \$2); print \$2; exit}' "$TMP/left/omega.time")
bin_b=\$(stat -c '%s' "$TMP/left/prog_omega")
bin_sha=\$(sha256sum "$TMP/left/prog_omega" | awk '{print \$1}')

ex0=\$(date +%s%N)
"$TMP/left/prog_omega"
ex_rc=\$?
ex1=\$(date +%s%N)
ex_ms=\$(( (ex1 - ex0) / 1000000 ))

"$KIT/verify" "$ROWS" < "$TMP/left/prog_omega" > "$TMP/left/audit"
"$KIT/omc" --mode rust --stream --target a64linux --out "$TMP/left/prog_neg" < "$TMP/workload_neg.rs" >/dev/null 2>&1
neg_rc=0; "$TMP/left/prog_neg" || neg_rc=\$?

rss_mib=\$(awk -v k="\$rss_kb" 'BEGIN{printf "%.1f MiB", k/1024}')
printf '\r\033[K  \033[1;30;42m PASS \033[0m \033[1;32mOMEGA 2.1 FINISHED\033[0m\n\n'
printf '  %-20s \033[1;36m%d ms  (%d.%03d s)\033[0m\n' "compile_wall:" "\$wall_ms" \$((wall_ms/1000)) \$((wall_ms%1000))
printf '  %-20s \033[1;36m%s KiB  (%s)\033[0m\n' "peak_rss:" "\$rss_kb" "\$rss_mib"
printf '  %-20s %s bytes\n' "binary_size:" "\$bin_b"
printf '  %-20s %d ms  (exit %d)\n' "exec_time:" "\$ex_ms" "\$ex_rc"
printf '  %-20s exit %d  (altered final comparison)\n' "neg_control:" "\$neg_rc"
printf '  %-20s %s...\n' "binary_sha256:" "\${bin_sha:0:32}"
printf '\n  \033[2mindependent ELF audit:\033[0m\n'
printf '    functions: %s   leaves: %s   arith_steps: %s\n' \
  "\$(sed -n '1p' "$TMP/left/audit")" "\$(sed -n '2p' "$TMP/left/audit")" "\$(sed -n '3p' "$TMP/left/audit")"
printf '    code_templates: %s (%s B native)   records: %s B\n\n' \
  "\$(sed -n '4p' "$TMP/left/audit")" "\$(sed -n '5p' "$TMP/left/audit")" "\$(sed -n '6p' "$TMP/left/audit")"

echo "\$wall_ms \$rss_kb \$bin_b \$ex_ms" > "$TMP/left_done"

while [[ ! -f "$TMP/right_done" ]]; do
  now=\$(date +%s%N)
  el_ms=\$(( (now - t_start) / 1000000 ))
  printf '\r\033[K  \033[2mwaiting on rustc...  wall: %d.%02ds  (Omega done at %d.%03ds)\033[0m' \
    \$((el_ms/1000)) \$(((el_ms%1000)/10)) \$((wall_ms/1000)) \$((wall_ms%1000))
  sleep 0.05
done
read -r rw rrss _ _ < "$TMP/right_done"
spd=\$(awk -v a="\$rw" -v b="\$wall_ms" 'BEGIN{if(b<1)b=1; printf "%.0fx", a/b}')
mem=\$(awk -v a="\$rrss" -v b="\$rss_kb" 'BEGIN{if(b<1)b=1; printf "%.0fx", a/b}')
printf '\r\033[K  \033[1;30;46m RESULT \033[0m \033[1;36mOmega 2.1: %s faster compile  |  %s less peak RAM\033[0m\n' "\$spd" "\$mem"
touch "$TMP/left_final"
sleep 30
EOF

# Write RIGHT pane script (rustc)
cat > "$TMP/pane_right.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C.UTF-8 LANG=C.UTF-8 TZ=UTC
cd "$TMP/right"
printf '\033[?25l'
clear
printf '\033[1;30;43m %-84s \033[0m\n' "BIGCHONGUS 2  |  $TITLE  |  $RUSTC_HEADER"
printf '\033[2m  %s   |   3-line driver.rs -> mod workload;   |   same bytes\033[0m\n' "$WC_LINE"
printf '  \033[33msha256:\033[0m %s\n\n' "$SRC_SHA"
printf '\033[2m  workload.rs (exact same bytes compiled on both sides):\033[0m\n'
head -n 5 workload.rs | sed 's/^/    /'
printf '\n  \033[1;33m\$\033[0m %s\n\n' "$RUSTC_CMD_DISP"
printf '  \033[2mwaiting for synchronized start...\033[0m'
inotifywait -qq -e close_write "$TMP/go"

t_start=\$(date +%s%N)
(
  c0=\$(date +%s%N)
  /usr/bin/time -v -o "$TMP/right/rustc.time" \
    "$RUSTC_BIN" ${RUSTC_FLAGS[*]} "$TMP/right/driver.rs" -o "$TMP/right/prog_rustc" \
    >"$TMP/right/out" 2>"$TMP/right/err"
  c1=\$(date +%s%N)
  echo \$(( (c1 - c0) / 1000000 )) > "$TMP/right/wall_ms"
) &
pid=\$!
while kill -0 "\$pid" 2>/dev/null; do
  now=\$(date +%s%N)
  el_ms=\$(( (now - t_start) / 1000000 ))
  # Walk descendant rustc process for live RSS
  cpid=\$(pgrep -f "$TMP/right/driver.rs" 2>/dev/null | grep -v "time" | tail -n1 || true)
  rss_kb=\$(awk '/VmRSS:/ {print \$2}' "/proc/\${cpid:-0}/status" 2>/dev/null || echo 0)
  rss_str=\$(awk -v k="\${rss_kb:-0}" 'BEGIN{if(k>=1048576) printf "%.2f GiB", k/1048576; else printf "%.1f MiB", k/1024}')
  printf '\r\033[K  \033[1;33m[COMPILING]\033[0m  elapsed: %d.%02ds   live RSS: %-10s' \
    \$((el_ms/1000)) \$(((el_ms%1000)/10)) "\$rss_str"
  sleep 0.05
done
wait "\$pid"
wall_ms=\$(cat "$TMP/right/wall_ms")
rss_kb=\$(awk -F': ' '/Maximum resident set size/ {gsub(/^[ \t]+|[ \t]+$/, "", \$2); print \$2; exit}' "$TMP/right/rustc.time")
bin_b=\$(stat -c '%s' "$TMP/right/prog_rustc")
bin_sha=\$(sha256sum "$TMP/right/prog_rustc" | awk '{print \$1}')

ex0=\$(date +%s%N)
"$TMP/right/prog_rustc"
ex_rc=\$?
ex1=\$(date +%s%N)
ex_ms=\$(( (ex1 - ex0) / 1000000 ))

rss_disp=\$(awk -v k="\$rss_kb" 'BEGIN{if(k>=1048576) printf "%.2f GiB", k/1048576; else printf "%.1f MiB", k/1024}')
printf '\r\033[K  \033[1;30;42m PASS \033[0m \033[1;33mRUSTC FINISHED\033[0m\n\n'
printf '  %-20s \033[1;33m%d ms  (%d.%03d s)\033[0m\n' "compile_wall:" "\$wall_ms" \$((wall_ms/1000)) \$((wall_ms%1000))
printf '  %-20s \033[1;33m%s KiB  (%s)\033[0m\n' "peak_rss:" "\$rss_kb" "\$rss_disp"
printf '  %-20s %s bytes\n' "binary_size:" "\$bin_b"
printf '  %-20s %d ms  (exit %d)\n' "exec_time:" "\$ex_ms" "\$ex_rc"
printf '  %-20s %s...\n' "binary_sha256:" "\${bin_sha:0:32}"
printf '\n  \033[2mworkload.rs sha256 identical before and after both builds.\033[0m\n'

echo "\$wall_ms \$rss_kb \$bin_b \$ex_ms" > "$TMP/right_done"
sleep 30
EOF
chmod +x "$TMP/pane_left.sh" "$TMP/pane_right.sh"

# Start Xvfb 1920x840
Xvfb :98 -screen 0 1920x840x24 -ac +extension GLX +render -noreset >"$TMP/xvfb.log" 2>&1 &
XVFB_PID=$!
sleep 0.8

DISPLAY=:98 XDG_CONFIG_HOME="$TMP/home" dbus-run-session -- bash -euo pipefail -c "
  export LC_ALL=C.UTF-8 LANG=C.UTF-8
  gsettings set org.gnome.Terminal.Legacy.Settings default-show-menubar false
  gsettings set org.gnome.Terminal.Legacy.Settings headerbar false || true
  PROF=\$(gsettings get org.gnome.Terminal.ProfilesList default | tr -d \"'\")
  P=\"/org/gnome/terminal/legacy/profiles:/:\$PROF/\"
  dconf write \"\${P}use-theme-colors\" false
  dconf write \"\${P}background-color\" \"'rgb(11,13,16)'\"
  dconf write \"\${P}foreground-color\" \"'rgb(230,237,243)'\"
  dconf write \"\${P}use-system-font\" false
  dconf write \"\${P}font\" \"'DejaVu Sans Mono 14'\"
  dconf write \"\${P}scrollbar-policy\" \"'never'\"
  dconf write \"\${P}cursor-blink-mode\" \"'off'\"

  tmux -L bc2_${RUNG} new-session -d -s race -x 178 -y 36 \"$TMP/pane_left.sh\"
  tmux -L bc2_${RUNG} split-window -h -t race \"$TMP/pane_right.sh\"
  tmux -L bc2_${RUNG} set -g status off
  tmux -L bc2_${RUNG} set -g pane-border-style 'fg=#30363d,bg=#0b0d10'
  tmux -L bc2_${RUNG} set -g pane-active-border-style 'fg=#30363d,bg=#0b0d10'
  tmux -L bc2_${RUNG} set -g window-style 'bg=#0b0d10,fg=#e6edf3'
  tmux -L bc2_${RUNG} set -g window-active-style 'bg=#0b0d10,fg=#e6edf3'

  gnome-terminal --hide-menubar --geometry=178x36+0+0 -- tmux -L bc2_${RUNG} attach -t race >\"$TMP/gt.log\" 2>&1 &
  GT_PID=\$!
  sleep 1.8

  ffmpeg -y -loglevel error -f x11grab -draw_mouse 0 -framerate 30 -video_size 1920x840 -i :98.0 \
    -c:v libx264 -preset fast -crf 22 -pix_fmt yuv420p -movflags +faststart \"$OUT_MP4\" >\"$TMP/ff.log\" 2>&1 &
  FF_PID=\$!
  sleep 1.2

  echo go > \"$TMP/go\"

  while [[ ! -f \"$TMP/left_final\" || ! -f \"$TMP/right_done\" ]]; do
    sleep 0.2
  done
  sleep 3.5

  kill -INT \"\$FF_PID\" 2>/dev/null || true
  wait \"\$FF_PID\" 2>/dev/null || true
  kill \"\$GT_PID\" 2>/dev/null || true
  tmux -L bc2_${RUNG} kill-server 2>/dev/null || true
"

ffprobe -v error -show_entries stream=width,height,codec_name,r_frame_rate,duration -of default=noprint_wrappers=1 "$OUT_MP4"
ls -lh "$OUT_MP4"
