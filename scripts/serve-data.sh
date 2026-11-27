#!/bin/sh
# Serve the pipeline's output to the app in the simulator, until the data is hosted.
# The app's default data address (RaindropDataURL in Config/Info.plist) points here.
set -eu
cd "$(dirname "$0")/../pipeline/out"
exec python3 -m http.server "${1:-8717}" --bind 127.0.0.1
