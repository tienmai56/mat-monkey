#!/usr/bin/env bash
# Records Mat Monkey's App Store app preview on an iPhone simulator (macOS + Xcode).
#
#   scripts/record-app-preview.sh [OUTPUT_DIR]
#
# Builds the MatMonkeyAppPreview scheme (the sample-data MatMindPrototype app and
# the AppPreviewTour UI test), records the simulator screen while the test walks
# through the main journeys, then encodes the part between the test's start/end
# marks with scripts/encode-app-preview.sh. Requires ffmpeg (brew install ffmpeg).
#
# Output: OUTPUT_DIR/mat-monkey-app-preview.mp4 (upload this), plus the raw
# recording, the test log and the result bundle with step screenshots.
# Set SIMULATOR_ID to pick a device; otherwise the largest available iPhone is used.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mkdir -p "${1:-$root/build/app-preview}" && cd "${1:-$root/build/app-preview}" && pwd)
derived="$out/DerivedData"
raw="$out/raw-recording.mov"
log="$out/app-preview-test.log"
result="$out/AppPreviewTour.xcresult"
rm -rf "$result" "$raw"

if [ -z "${SIMULATOR_ID:-}" ]; then
  SIMULATOR_ID=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
rows = [d for runtime, ds in json.load(sys.stdin)["devices"].items() if "iOS" in runtime for d in ds]
for name in ("iPhone 17 Pro Max", "iPhone 16 Pro Max", "Pro Max", "Plus", "iPhone 17 Pro", "iPhone"):
    match = [d for d in rows if name in d["name"]]
    if match:
        print(match[-1]["udid"]); break
')
fi
[ -n "$SIMULATOR_ID" ] || { echo "No iPhone simulator is available" >&2; exit 1; }
echo "Simulator: $(xcrun simctl list devices | grep "$SIMULATOR_ID" | head -1 | sed 's/^ *//')"

xcrun simctl boot "$SIMULATOR_ID" 2>/dev/null || true
xcrun simctl bootstatus "$SIMULATOR_ID" -b
open -a Simulator --args -CurrentDeviceUDID "$SIMULATOR_ID" || true
xcrun simctl ui "$SIMULATOR_ID" appearance light || true
xcrun simctl status_bar "$SIMULATOR_ID" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100

cd "$root"
xcodebuild build-for-testing -scheme MatMonkeyAppPreview -derivedDataPath "$derived" \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" CODE_SIGNING_ALLOWED=NO -quiet

# Start recording and note when the first frame is written.
recorder_log="$out/recorder.log"
xcrun simctl io "$SIMULATOR_ID" recordVideo --codec=h264 --force "$raw" 2>"$recorder_log" &
recorder=$!
for _ in $(seq 1 100); do
  grep -q "Recording started" "$recorder_log" 2>/dev/null && break
  sleep 0.1
done
recording_started=$(python3 -c 'import time; print(f"{time.time():.3f}")')

status=0
xcodebuild test-without-building -scheme MatMonkeyAppPreview -derivedDataPath "$derived" \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -resultBundlePath "$result" \
  -only-testing:MatMonkeyAppPreviewUITests/AppPreviewTour/testRecordAppPreview \
  CODE_SIGNING_ALLOWED=NO >"$log" 2>&1 || status=$?

kill -INT "$recorder"
wait "$recorder" || true
xcrun simctl status_bar "$SIMULATOR_ID" clear || true
[ "$status" -eq 0 ] || echo "Some tour steps failed (exit $status); see $log. Encoding what was recorded." >&2

mark() { awk -v name="$1" '$1 == "APP_PREVIEW_MARK" && $2 == name { print $3; exit }' "$log"; }
start_mark=$(mark start); end_mark=$(mark end)
if [ -z "$start_mark" ] || [ -z "$end_mark" ]; then
  echo "The test did not reach its start/end marks; see $log" >&2
  exit 1
fi
start=$(awk -v m="$start_mark" -v r="$recording_started" 'BEGIN { s = m - r; printf "%.3f", (s < 0 ? 0 : s) }')
end=$(awk -v m="$end_mark" -v r="$recording_started" 'BEGIN { printf "%.3f", m - r }')

"$root/scripts/encode-app-preview.sh" "$raw" "$out/mat-monkey-app-preview.mp4" "$start" "$end"
echo "App preview: $out/mat-monkey-app-preview.mp4"
exit "$status"
