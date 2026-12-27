#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Universal 1920x840 @ 30fps H.264 split-screen live terminal video studio.
# Runs LEFT_SH and RIGHT_SH live side by side inside an isolated obsidian
# gnome-terminal + tmux session on Xvfb :98 with synchronized start via $SYNC_DIR/go.
#
# Usage:
#   record_split_studio.sh <left.sh> <right.sh> <out.mp4> <tag> [sync_dir] [hold_sec]
set -euo pipefail
export LC_ALL=C.UTF-8 LANG=C.UTF-8 TZ=UTC

LEFT_SH="${1:?missing left.sh}"
RIGHT_SH="${2:?missing right.sh}"
OUT_MP4="${3:?missing out.mp4}"
TAG="${4:-studio}"
SYNC_DIR="${5:-$(mktemp -d /tmp/bc2-studio-XXXXXX)}"
HOLD_SEC="${6:-3.5}"

TMP="$(mktemp -d /tmp/bc2-xvfb-XXXXXX)"
XVFB_PID=""
FF_PID=""
SOCK="bc2_${TAG}_$$"
cleanup() {
  [[ -n "$FF_PID" ]] && kill -INT "$FF_PID" 2>/dev/null || true
  [[ -n "$XVFB_PID" ]] && kill "$XVFB_PID" 2>/dev/null || true
  tmux -L "$SOCK" kill-server 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

mkdir -p "$TMP/home" "$SYNC_DIR" "$(dirname "$OUT_MP4")"
rm -f "$SYNC_DIR/left_done" "$SYNC_DIR/right_done" "$SYNC_DIR/all_done"
touch "$SYNC_DIR/go"
chmod +x "$LEFT_SH" "$RIGHT_SH"

# Pick a free X display (:94..:99)
DISP=":98"
for d in 98 97 96 95 94; do
  if [[ ! -e "/tmp/.X${d}-lock" ]]; then
    DISP=":${d}"
    break
  fi
done

Xvfb "$DISP" -screen 0 1920x840x24 -ac +extension GLX +render -noreset >"$TMP/xvfb.log" 2>&1 &
XVFB_PID=$!
sleep 0.8

DISPLAY="$DISP" XDG_CONFIG_HOME="$TMP/home" SYNC_DIR="$SYNC_DIR" dbus-run-session -- bash -euo pipefail -c "
  export LC_ALL=C.UTF-8 LANG=C.UTF-8 SYNC_DIR=\"$SYNC_DIR\"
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

  tmux -L \"$SOCK\" new-session -d -s race -x 178 -y 36 \"SYNC_DIR='$SYNC_DIR' '$LEFT_SH'\"
  tmux -L \"$SOCK\" split-window -h -t race \"SYNC_DIR='$SYNC_DIR' '$RIGHT_SH'\"
  tmux -L \"$SOCK\" set -g status off
  tmux -L \"$SOCK\" set -g pane-border-style 'fg=#30363d,bg=#0b0d10'
  tmux -L \"$SOCK\" set -g pane-active-border-style 'fg=#30363d,bg=#0b0d10'
  tmux -L \"$SOCK\" set -g window-style 'bg=#0b0d10,fg=#e6edf3'
  tmux -L \"$SOCK\" set -g window-active-style 'bg=#0b0d10,fg=#e6edf3'

  gnome-terminal --hide-menubar --geometry=178x36+0+0 -- tmux -L \"$SOCK\" attach -t race >\"$TMP/gt.log\" 2>&1 &
  GT_PID=\$!
  sleep 1.8

  ffmpeg -y -loglevel error -f x11grab -draw_mouse 0 -framerate 30 -video_size 1920x840 -i \"${DISP}.0\" \
    -c:v libx264 -preset fast -crf 23 -pix_fmt yuv420p -movflags +faststart \"$OUT_MP4\" >\"$TMP/ff.log\" 2>&1 &
  FF_PID=\$!
  sleep 1.0

  echo go > \"$SYNC_DIR/go\"

  elapsed=0
  while [[ ! -f \"$SYNC_DIR/left_done\" || ! -f \"$SYNC_DIR/right_done\" ]]; do
    sleep 0.2
    elapsed=\$((elapsed + 1))
    if [[ \$elapsed -gt 1500 ]]; then
      echo 'Studio timeout (300s)' >&2
      break
    fi
  done
  sleep \"$HOLD_SEC\"

  kill -INT \"\$FF_PID\" 2>/dev/null || true
  wait \"\$FF_PID\" 2>/dev/null || true
  kill \"\$GT_PID\" 2>/dev/null || true
  tmux -L \"$SOCK\" kill-server 2>/dev/null || true
"

ffprobe -v error -show_entries stream=width,height,codec_name,r_frame_rate,duration -of default=noprint_wrappers=1 "$OUT_MP4"
ls -lh "$OUT_MP4"
