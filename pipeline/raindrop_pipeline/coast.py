"""How far the end of each river network lies from the sea.

Natural Earth's 1:10 million coastline is a set of lines with no attributes.
A network that ends within `COAST_KM` of one reaches the sea; one that ends
further inland, outside any lake, ends in a dry basin. In the regions measured
the two groups are far apart: river mouths lie within 5 km of the drawn coast
and inland ends more than 10 km from it.
"""

from __future__ import annotations

import numpy as np

from . import names
from .network import COORD_SCALE, Network

COAST_KM = 10.0


def load_coastline(zip_path: str, west: float, south: float, east: float, north: float) -> names.NamedLines:
    """The coastline within a box (degrees), as closely spaced points."""
    from . import shapefile

    parts = []
    for feature in shapefile.read_zip(zip_path):
        for part in feature.parts:
            if part[:, 0].max() >= west and part[:, 0].min() <= east and part[:, 1].max() >= south and part[:, 1].min() <= north:
                parts.append(("coast", part))
    return names.build_lines(parts, step_km=0.5)


def network_ends(net: Network) -> np.ndarray:
    """Positions of the reaches where a network ends: nothing downstream, in this region or another."""
    return np.flatnonzero((net.downstream < 0) & (net.downstream_linkno <= 0))


def reaches_the_sea(net: Network, coastline: names.NamedLines, coast_km: float = COAST_KM) -> np.ndarray:
    """True for every reach that ends a network within `coast_km` of the coastline."""
    ends = network_ends(net)
    result = np.zeros(len(net), dtype=bool)
    if len(ends) == 0:
        return result
    points = net.coords[net.offsets[ends + 1] - 1] / COORD_SCALE
    distance, _ = names.nearest_line_point(coastline, points)
    result[ends] = distance <= coast_km
    return result


def coastline_for(net: Network, zip_path: str, margin: float = 0.5) -> names.NamedLines:
    """The coastline around a region's network ends."""
    ends = network_ends(net)
    points = net.coords[net.offsets[ends + 1] - 1] / COORD_SCALE
    west, south = points.min(axis=0) - margin
    east, north = points.max(axis=0) + margin
    return load_coastline(zip_path, west, south, east, north)
