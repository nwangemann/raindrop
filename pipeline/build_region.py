"""Build tiles and the trunk for one region.

Usage: python build_region.py data/geoglows/streams_714.gpkg 714 out

If `lakes_NNN.gpkg` lies beside the streams file, reaches that run through a
lake and journeys that end in one are marked.
"""

import json
import os
import sys
import time

from raindrop_pipeline import lakes, tiles
from raindrop_pipeline.network import load_cached

source, region, root = sys.argv[1], int(sys.argv[2]), sys.argv[3]
started = time.time()
net = load_cached(source)
in_lake = ending = None
lakes_file = os.path.join(os.path.dirname(source), f"lakes_{region}.gpkg")
if os.path.exists(lakes_file):
    region_lakes = lakes.load_lakes(lakes_file)
    lake_of = lakes.reaches_in_lakes(net, region_lakes)
    in_lake, ending = lake_of != lakes.NO_LAKE, lakes.endings(net, region_lakes, lake_of)
stats = tiles.write_region(net, region, root, in_lake, ending)
stats["reaches_in_lakes"] = 0 if in_lake is None else int(in_lake.sum())
stats["inland_lake_endings"] = 0 if ending is None else int((ending == lakes.ENDING_INLAND_LAKE).sum())
stats["seconds"] = round(time.time() - started, 1)
print(json.dumps(stats, indent=2))
