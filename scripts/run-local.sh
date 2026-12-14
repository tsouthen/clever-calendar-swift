#!/bin/bash
# Builds a signed Debug copy of Clever Calendar and launches it.
#
# Usage: scripts/run-local.sh [--logs]
#   --logs   run the executable in this terminal so its output shows here (Ctrl-C to quit)
#
# This copy shares the installed app's bundle ID, so it uses the same calendars, settings and
# keychain items. A previous copy started by this script is quit automatically; if the installed
# app is running instead, the script stops (don't run both at once).
set -euo pipefail

cd "$(dirname "$0")/.."
APP="build/DerivedData/Build/Products/Debug/Clever Calendar.app"

LOCAL_EXE="$PWD/$APP/Contents/MacOS/Clever Calendar"
if pgrep -x "Clever Calendar" >/dev/null; then
  if pgrep -xf "$LOCAL_EXE" >/dev/null; then
    pkill -xf "$LOCAL_EXE"
    sleep 1
  else
    echo "The installed Clever Calendar is running; quit it first." >&2
    exit 1
  fi
fi

xcodegen generate >/dev/null
if ! output="$(xcodebuild build -project CleverCalendar.xcodeproj -scheme CleverCalendar \
    -configuration Debug -destination 'platform=macOS' -derivedDataPath build/DerivedData -quiet 2>&1)"; then
  echo "$output" | grep -E "error:" >&2 || echo "$output" >&2
  echo "Build failed." >&2
  exit 1
fi

if [[ "${1:-}" == "--logs" ]]; then
  exec "$APP/Contents/MacOS/Clever Calendar"
else
  open "$APP"
fi
