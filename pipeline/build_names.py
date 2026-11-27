"""Name one region's reaches and print how much of it is named.

Usage: python build_names.py data/geoglows/streams_714.gpkg

Needs the Natural Earth river archives in data/naturalearth/ and the GeoNames
dump at data/geonames/allCountries.zip.
"""

import glob
import json
import sys
import time

import numpy as np

from raindrop_pipeline import geonames, names
from raindrop_pipeline.network import COORD_SCALE, load_cached

started = time.time()
net = load_cached(sys.argv[1])
lines = names.natural_earth_lines(sorted(glob.glob("data/naturalearth/ne_10m_rivers_*.zip")))
lon, lat = net.coords[:, 0] / COORD_SCALE, net.coords[:, 1] / COORD_SCALE
streams = (
    geonames.load_cached("data/geonames/allCountries.zip")
    .with_codes(geonames.STREAM_CODES)
    .within(lon.min(), lat.min(), lon.max(), lat.max())
)
reach_names, stats = names.name_reaches(net, lines, np.stack([streams.lon, streams.lat], axis=1), streams.names)
named = reach_names.index != names.NO_NAME
stats["distinct_names"] = len(set(reach_names.index[named].tolist()))
stats["seconds"] = round(time.time() - started, 1)
print(json.dumps(stats, indent=2))
print("order  reaches   named  by length  from lines  from points")
for order, count, share, length_share in names.coverage_by_order(net, named):
    of_order = net.order == order
    from_lines = np.isin(reach_names.source[of_order], (names.SOURCE_LINE, names.SOURCE_LINE_AND_POINT)).mean()
    from_points = (reach_names.source[of_order] == names.SOURCE_POINT).mean()
    print(f"{order:5d}  {count:7d}  {share:>6.1%}  {length_share:>9.1%}  {from_lines:>10.1%}  {from_points:>11.1%}")
print(f"order 4 and above: {named[net.order >= 4].mean():.1%} of reaches named; all orders: {named.mean():.1%}")
