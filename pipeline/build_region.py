"""Build tiles and the trunk for one region.

Usage: python build_region.py data/geoglows/streams_714.gpkg 714 out

If `lakes_NNN.gpkg` lies beside the streams file, reaches that run through a
lake and journeys that end in one are marked. If the Natural Earth river
archives are in data/naturalearth/ and the GeoNames dump is at
data/geonames/allCountries.zip, rivers and lakes are named.
"""

import glob
import json
import os
import sys
import time

import numpy as np

from raindrop_pipeline import geonames, lakes, names, tiles
from raindrop_pipeline.network import COORD_SCALE, load_cached

NATURAL_EARTH = sorted(glob.glob("data/naturalearth/ne_10m_rivers_*.zip"))
GEONAMES = "data/geonames/allCountries.zip"

source, region, root = sys.argv[1], int(sys.argv[2]), sys.argv[3]
started = time.time()
net = load_cached(source)
stats = {}

in_lake = ending = lake_of = region_lakes = None
lakes_file = os.path.join(os.path.dirname(source), f"lakes_{region}.gpkg")
if os.path.exists(lakes_file):
    region_lakes = lakes.load_lakes(lakes_file)
    lake_of = lakes.reaches_in_lakes(net, region_lakes)
    in_lake, ending = lake_of != lakes.NO_LAKE, lakes.endings(net, region_lakes, lake_of)

labels = name_index = reservoir = None
if NATURAL_EARTH and os.path.exists(GEONAMES):
    lon, lat = net.coords[:, 0] / COORD_SCALE, net.coords[:, 1] / COORD_SCALE
    places = geonames.load_cached(GEONAMES).within(lon.min(), lat.min(), lon.max(), lat.max())
    streams = places.with_codes(geonames.STREAM_CODES)
    river_names, _ = names.name_reaches(
        net, names.natural_earth_lines(NATURAL_EARTH), np.stack([streams.lon, streams.lat], axis=1), streams.names
    )
    lake_names = None
    if region_lakes is not None:
        points = places.with_codes(geonames.LAKE_CODES)
        lake_names, lake_stats = lakes.name_lakes(
            net, region_lakes, lake_of, np.stack([points.lon, points.lat], axis=1), points.names,
            points.alternates, np.char.startswith(points.codes, "RSV"),
        )
        reservoir = lake_names.reservoir
        stats.update(lake_stats)
    labels, name_index = names.labels(
        river_names, names.full_line_names(NATURAL_EARTH), in_lake,
        None if lake_names is None else lake_names.names, None if lake_names is None else lake_names.index,
    )
    stats["reaches_named"] = int((name_index != names.NO_NAME).sum())

stats.update(tiles.write_region(net, region, root, in_lake, ending, labels, name_index, reservoir))
stats["reaches_in_lakes"] = 0 if in_lake is None else int(in_lake.sum())
stats["inland_lake_endings"] = 0 if ending is None else int((ending == lakes.ENDING_INLAND_LAKE).sum())
stats["seconds"] = round(time.time() - started, 1)
print(json.dumps(stats, indent=2))
