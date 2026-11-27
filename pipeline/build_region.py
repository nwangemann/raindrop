"""Build tiles and the trunk for one region.

Usage: python build_region.py data/geoglows/streams_714.gpkg 714 out

If `lakes_NNN.gpkg` lies beside the streams file, reaches that run through a
lake are marked, and so is how each network ends (in an inland lake, or with
Natural Earth's coastline archive in data/naturalearth/, at the sea or in a
dry basin; with its marine areas archive too, the sea is named). If the Natural Earth river
archives are in data/naturalearth/ and the GeoNames dump is at
data/geonames/allCountries.zip, rivers and lakes are named; Natural Earth's
lake archives in the same folder, when there, name lakes first.
"""

import glob
import json
import os
import sys
import time

import numpy as np

from raindrop_pipeline import coast, geonames, lakes, names, tiles
from raindrop_pipeline.network import COORD_SCALE, load_cached

NATURAL_EARTH = sorted(glob.glob("data/naturalearth/ne_10m_rivers_*.zip"))
NATURAL_EARTH_LAKES = sorted(glob.glob("data/naturalearth/ne_10m_lakes*.zip"))
COASTLINE = "data/naturalearth/ne_10m_coastline.zip"
SEAS = "data/naturalearth/ne_10m_geography_marine_polys.zip"
GEONAMES = "data/geonames/allCountries.zip"

source, region, root = sys.argv[1], int(sys.argv[2]), sys.argv[3]
started = time.time()
net = load_cached(source)
stats = {}

in_lake = ending = lake_of = region_lakes = at_sea = None
lakes_file = os.path.join(os.path.dirname(source), f"lakes_{region}.gpkg")
if os.path.exists(lakes_file):
    region_lakes = lakes.load_lakes(lakes_file)
    lake_of = lakes.reaches_in_lakes(net, region_lakes)
    at_sea = coast.reaches_the_sea(net, coast.coastline_for(net, COASTLINE)) if os.path.exists(COASTLINE) else None
    in_lake, ending = lake_of != lakes.NO_LAKE, lakes.endings(net, region_lakes, lake_of, at_sea)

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
            points.alternates, np.char.startswith(points.codes, "RSV"), lakes.load_named_outlines(NATURAL_EARTH_LAKES),
        )
        reservoir = lake_names.reservoir
        stats.update(lake_stats)
    labels, name_index = names.labels(
        river_names, names.full_line_names(NATURAL_EARTH), in_lake,
        None if lake_names is None else lake_names.names, None if lake_names is None else lake_names.index,
    )
    stats["reaches_named"] = int((name_index != names.NO_NAME).sum())

ending_name_index = None
if at_sea is not None and os.path.exists(SEAS):
    sea_list, sea_index = coast.sea_names(net, at_sea, coast.load_seas(SEAS))
    labels = list(labels or [])
    ending_name_index = np.where(sea_index >= 0, sea_index + len(labels), names.NO_NAME).astype(np.int32)
    labels += sea_list
    if name_index is None:
        name_index = np.full(len(net), names.NO_NAME, dtype=np.int32)
    stats["seas"] = {name: int((sea_index == at).sum()) for at, name in enumerate(sea_list)}
    stats["mouths_without_a_sea"] = int((at_sea & (sea_index < 0)).sum())

stats.update(tiles.write_region(net, region, root, in_lake, ending, labels, name_index, reservoir, ending_name_index))
stats["reaches_in_lakes"] = 0 if in_lake is None else int(in_lake.sum())
for label, kind in (("inland_lake", lakes.ENDING_INLAND_LAKE), ("ocean", lakes.ENDING_OCEAN), ("dry_basin", lakes.ENDING_DRY_SINK)):
    stats[f"{label}_endings"] = 0 if ending is None else int((ending == kind).sum())
stats["seconds"] = round(time.time() - started, 1)
print(json.dumps(stats, indent=2))
