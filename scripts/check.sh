#!/bin/sh
# Full local check: core unit tests, then a build of the app and its UI tests for the simulator.
set -eu
cd "$(dirname "$0")/.."

echo "==> RaindropCore tests"
swift test --package-path RaindropCore --quiet

if [ -x pipeline/.venv/bin/python ]; then
  echo "==> Pipeline tests"
  (cd pipeline && .venv/bin/python -m pytest -q)
fi

echo "==> App and UI test build (iOS Simulator)"
mkdir -p build
if ! xcodebuild \
  -project Raindrop.xcodeproj \
  -scheme Raindrop \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build \
  -quiet \
  build-for-testing >build/check.log 2>&1; then
  # The raw log repeats each compiler command; show only the diagnostics.
  grep -E '(error|warning):' build/check.log | sort -u
  echo "==> BUILD FAILED (full log: build/check.log)"
  exit 1
fi
grep -E 'warning:' build/check.log | sort -u || true

echo "==> OK"
