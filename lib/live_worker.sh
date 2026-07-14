#!/bin/bash
set -euo pipefail

PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
ROOT=$1
target=$2
directory=$3
fifo=${4:-}
capture="$ROOT/bin/agent-screen-capture"

hls=(
  -f hls -hls_time 1 -hls_list_size 6
  -hls_flags delete_segments+independent_segments+omit_endlist+temp_file
  -hls_segment_type fmp4 -hls_fmp4_init_filename init.mp4
  -hls_segment_filename "$directory/seg%05d.m4s"
)

encode_hls() {
  ffmpeg -hide_banner -loglevel error -f h264 -framerate 30 -i - \
    -c:v h264_videotoolbox -realtime 1 -b:v 4000k -g 30 \
    -force_key_frames 'expr:gte(t,n_forced*1)' -pix_fmt yuv420p -an \
    "${hls[@]}" "$directory/index.m3u8"
}

case "$target" in
  sim)
    "$capture" --window-app Simulator --fps 30 --bitrate 4000000 | encode_hls
    ;;
  screen)
    "$capture" --display 0 --fps 30 --bitrate 4000000 | encode_hls
    ;;
  android)
    while :; do adb exec-out screenrecord --output-format=h264 --time-limit 180 - || break; done >"$fifo" &
    recorder=$!
    trap 'kill "$recorder" 2>/dev/null || true' EXIT
    ffmpeg -hide_banner -loglevel error -f h264 -i "$fifo" \
      -c:v h264_videotoolbox -realtime 1 -b:v 4000k -g 30 \
      -force_key_frames 'expr:gte(t,n_forced*1)' -pix_fmt yuv420p -an \
      "${hls[@]}" "$directory/index.m3u8"
    ;;
  *)
    echo "unknown live target: $target" >&2
    exit 64
    ;;
esac

