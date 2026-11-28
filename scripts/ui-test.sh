#!/bin/sh
# Run the UI tests in an iOS Simulator. They drive a real drop near Denver, so the
# river data must be reachable: packed into the app (scripts/pack-data.sh), or from the local
# data server, which this starts if none is answering.
#
# usage: scripts/ui-test.sh [simulator name or id]   (default: iPhone 17 Pro)
set -eu
cd "$(dirname "$0")/.."

device="${1:-iPhone 17 Pro}"
case "$device" in
  *-*-*-*-*) ;;
  *)
    # A name alone makes xcodebuild look for it on the newest installed iOS, where it may not exist.
    found=$(xcrun simctl list devices available | sed -nE "s/^ +$device \\(([0-9A-F-]{36})\\).*/\\1/p" | head -1)
    if [ -z "$found" ]; then
      echo "==> No simulator named '$device'"
      exit 1
    fi
    device="$found"
    ;;
esac
destination="platform=iOS Simulator,id=$device"

server=""
if [ -f Raindrop/rivers.pack ]; then
  echo "==> Using the river data packed into the app"
elif ! curl -s -o /dev/null -m 3 http://localhost:8717/; then
  if [ ! -d pipeline/out ]; then
    echo "==> No river data: build a region into pipeline/out first (see docs/architecture.md)"
    exit 1
  fi
  echo "==> Starting the data server"
  ./scripts/serve-data.sh >/dev/null 2>&1 &
  server=$!
  trap 'kill "$server" 2>/dev/null || true' EXIT
  sleep 1
fi

echo "==> UI tests ($device)"
mkdir -p build
if ! xcodebuild \
  -project Raindrop.xcodeproj \
  -scheme Raindrop \
  -configuration Debug \
  -destination "$destination" \
  -derivedDataPath build \
  -parallel-testing-enabled NO \
  test >build/ui-test.log 2>&1; then
  grep -E "(error:|failed|Test Case .* failed)" build/ui-test.log | sort -u | head -40
  echo "==> UI TESTS FAILED (full log: build/ui-test.log)"
  exit 1
fi
grep -E "Test Case .* passed|Executed [0-9]+ tests" build/ui-test.log | sort -u
echo "==> OK"
