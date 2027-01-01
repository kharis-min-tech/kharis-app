#!/bin/bash
# Records the App Review demo (integration_test/review_demo_test.dart) on the
# booted iOS simulator: a fresh install, a clean status bar, then a screen
# recording from the moment the app launches until the demo ends.
#
# Usage (from app/):  scripts/record_review_demo.sh
#
# Environment:
#   DEMO_DEVICE  simulator or iPhone id (default: the booted simulator). On
#                an iPhone the phone records itself: start Screen Recording
#                in Control Center before running, stop it at the Welcome
#                screen. The app is deleted from the phone first.
#   DEMO_IPHONE_RECORDER  a recorder for the phone's screen over USB (the
#                QuickTime source): run as "<recorder> record <file>", stopped
#                with SIGINT. When set, the Mac records the phone instead.
#   DEMO_EMAIL   email for the account the demo creates and then deletes
#                (default: review.demo@kharis.org)
#   DEMO_OUT     the video file (default: ~/Desktop/kharis-review-demo.mp4)
#
# The account's password is generated per run, kept in a private temp file
# and never printed. The demo deletes the account at the end; if a run stops
# earlier, the script says so and names the email to clean up.
set -uo pipefail

BUNDLE="com.kharis.church"
APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$APP_DIR"

DEVICE="${DEMO_DEVICE:-$(xcrun simctl list devices booted | sed -n 's/.*(\([0-9A-F-]\{36\}\)) (Booted).*/\1/p' | head -n1)}"
EMAIL="${DEMO_EMAIL:-review.demo@kharis.org}"
OUT="${DEMO_OUT:-$HOME/Desktop/kharis-review-demo.mp4}"
if [ -z "$DEVICE" ]; then
  echo "No booted simulator. Boot one (open -a Simulator) or set DEMO_DEVICE." >&2
  exit 64
fi

WORK="$(mktemp -d)"
chmod 700 "$WORK"
DEFINES="$WORK/demo.json"
python3 - "$DEFINES" "$EMAIL" <<'PY'
import json, secrets, sys
path, email = sys.argv[1], sys.argv[2]
password = "Kharis-" + secrets.token_urlsafe(9) + "-7"
with open(path, "w") as f:
    json.dump({"DEMO_EMAIL": email, "DEMO_PASSWORD": password}, f)
PY
chmod 600 "$DEFINES"
LOG="$WORK/run.log"
REC_PID=""

cleanup() {
  [ -n "$REC_PID" ] && kill -INT "$REC_PID" 2>/dev/null && wait "$REC_PID" 2>/dev/null
  xcrun simctl status_bar "$DEVICE" clear >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

ENV_ARGS=()
if [ -f env.json ]; then
  ENV_ARGS=(--dart-define-from-file=env.json)
else
  echo "warning: no env.json; the Bible and YouTube videos may not load" >&2
fi

PHYSICAL=0
xcrun simctl list devices | grep -q "$DEVICE" || PHYSICAL=1

if [ "$PHYSICAL" = 1 ]; then
  echo "iPhone $DEVICE, demo account $EMAIL. The phone records itself."
  xcrun devicectl device uninstall app --device "$DEVICE" "$BUNDLE" \
    >/dev/null 2>&1 || true
else
  echo "simulator $DEVICE, demo account $EMAIL, video $OUT"
  xcrun simctl uninstall "$DEVICE" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl status_bar "$DEVICE" override --time 9:41 --dataNetwork wifi \
    --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 \
    --batteryState charged --batteryLevel 100 >/dev/null 2>&1 || true
  rm -f "$OUT"
fi

start_recording() {
  [ -n "$REC_PID" ] && return
  if [ "$PHYSICAL" = 1 ]; then
    [ -z "${DEMO_IPHONE_RECORDER:-}" ] && return
    "$DEMO_IPHONE_RECORDER" record "$OUT" >"$WORK/record.log" 2>&1 &
  else
    xcrun simctl io "$DEVICE" recordVideo --codec=h264 --force "$OUT" \
      >"$WORK/record.log" 2>&1 &
  fi
  REC_PID=$!
  echo "recording started"
}

flutter test integration_test/review_demo_test.dart \
  -d "$DEVICE" \
  ${ENV_ARGS[@]+"${ENV_ARGS[@]}"} \
  --dart-define-from-file="$DEFINES" \
  --timeout none 2>&1 |
  tee "$LOG" |
  while IFS= read -r line; do
    printf '%s\n' "$line"
    # The demo launches the app: record from here, so the video starts with
    # the launch (not the test runner's "Test starting..." screen).
    if [[ "$line" == *KSTEP:launch* ]]; then
      start_recording
    fi
  done
STATUS=${PIPESTATUS[0]}

# The recorder was started in the pipeline's subshell; stop every recorder
# writing this file.
pkill -INT -f "recordVideo --codec=h264 --force $OUT" 2>/dev/null || true
pkill -INT -f "record $OUT" 2>/dev/null || true
sleep 3

if grep -q 'KSTEP:done' "$LOG"; then
  echo "Demo finished; the demo account was deleted in the app."
else
  last="$(grep -o 'KSTEP:[a-z-]*' "$LOG" | tail -n1)"
  echo "Demo stopped early (last step: ${last#KSTEP:}). If it got past" \
    "'register', delete the account $EMAIL from the backend." >&2
fi
if [ "$PHYSICAL" = 1 ] && [ -z "${DEMO_IPHONE_RECORDER:-}" ]; then
  echo "Stop the Screen Recording on the phone; the video is in Photos."
else
  [ -s "$OUT" ] && echo "video: $OUT" || echo "no video was written" >&2
fi
exit "$STATUS"
