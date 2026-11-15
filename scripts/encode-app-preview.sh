#!/usr/bin/env bash
# Turns a raw simulator recording into an App Store app preview.
#
#   scripts/encode-app-preview.sh RAW.mov OUT.mp4 [START_SECONDS] [END_SECONDS]
#
# START/END trim the recording (seconds from its first frame). The kept part is
# sped up evenly when longer than TARGET_SECONDS (default 29.5) so the result
# fits Apple's 15–30 second limit.
#
# Output matches App Store Connect's iPhone 6.9"/6.5" preview spec:
#   886 × 1920 portrait, 30 fps, H.264 High, ~10 Mbps, stereo AAC 256 kbps
#   48 kHz (a silent track; App Store Connect expects one), .mp4.
# Override the size with WIDTH/HEIGHT (for example 1080 × 1920 for 5.5").
set -euo pipefail

raw=${1:?usage: encode-app-preview.sh RAW.mov OUT.mp4 [START] [END]}
out=${2:?usage: encode-app-preview.sh RAW.mov OUT.mp4 [START] [END]}
start=${3:-0}
end=${4:-}
width=${WIDTH:-886}
height=${HEIGHT:-1920}
target=${TARGET_SECONDS:-29.5}

command -v ffmpeg >/dev/null || { echo "ffmpeg is required (brew install ffmpeg)" >&2; exit 1; }

duration=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$raw")
[ -n "$end" ] || end=$duration
kept=$(awk -v s="$start" -v e="$end" 'BEGIN { printf "%.3f", e - s }')
speed=$(awk -v k="$kept" -v t="$target" 'BEGIN { printf "%.4f", (k > t ? k / t : 1) }')
final=$(awk -v k="$kept" -v x="$speed" 'BEGIN { printf "%.3f", k / x }')
echo "Keeping ${kept}s from ${start}s; speed ×${speed}; final ${final}s"
if awk -v f="$final" 'BEGIN { exit !(f < 15) }'; then
  echo "The kept part is under 15 seconds, the App Store minimum." >&2
  exit 1
fi
if awk -v x="$speed" 'BEGIN { exit !(x > 1.6) }'; then
  echo "Warning: speeding up ×${speed}; consider shortening the tour." >&2
fi

# Cover the frame, then centre-crop the few pixels the aspect ratios differ by.
filters="setpts=(PTS-STARTPTS)/${speed},fps=30,scale=${width}:${height}:force_original_aspect_ratio=increase:flags=lanczos,crop=${width}:${height},setsar=1,format=yuv420p"

mkdir -p "$(dirname "$out")"
ffmpeg -hide_banner -loglevel warning -y \
  -ss "$start" -t "$kept" -i "$raw" \
  -f lavfi -i "anullsrc=channel_layout=stereo:sample_rate=48000" \
  -map 0:v:0 -map 1:a:0 \
  -vf "$filters" \
  -c:v libx264 -profile:v high -level:v 4.0 -preset slow \
  -b:v 10M -maxrate 12M -bufsize 20M -r 30 \
  -c:a aac -b:a 256k -ar 48000 -ac 2 \
  -t "$final" -movflags +faststart \
  "$out"

ffprobe -v error -select_streams v:0 \
  -show_entries stream=codec_name,profile,width,height,r_frame_rate:format=duration,size \
  -of default=noprint_wrappers=1 "$out"
