#!/bin/sh
# Pack the built river data into one file inside the app's folder, so the next build of the
# app carries it and needs no data server. Delete Raindrop/rivers.pack to go back to fetching.
#
# usage: scripts/pack-data.sh [built folder]   (default: pipeline/out)
set -eu
cd "$(dirname "$0")/.."

built="${1:-pipeline/out}"
if [ ! -d "$built/tiles" ]; then
  echo "==> No built data in $built: build a region first (see README)"
  exit 1
fi
python="python3"
[ -x pipeline/.venv/bin/python ] && python="pipeline/.venv/bin/python"
PYTHONPATH=pipeline "$python" pipeline/pack_out.py "$built" Raindrop/rivers.pack
