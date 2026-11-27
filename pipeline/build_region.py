"""Build tiles and the trunk for one region.

Usage: python build_region.py data/geoglows/streams_714.gpkg 714 out
"""

import json
import sys
import time

from raindrop_pipeline import tiles
from raindrop_pipeline.network import load_cached

source, region, root = sys.argv[1], int(sys.argv[2]), sys.argv[3]
started = time.time()
stats = tiles.write_region(load_cached(source), region, root)
stats["seconds"] = round(time.time() - started, 1)
print(json.dumps(stats, indent=2))
