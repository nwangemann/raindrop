"""How far the end of each river network lies from the sea.

Natural Earth's 1:10 million coastline is a set of lines with no attributes.
A network that ends within `COAST_KM` of one reaches the sea; one that ends
further inland, outside any lake, ends in a dry basin. In the regions measured
the two groups are far apart: river mouths lie within 5 km of the drawn coast
and inland ends more than 10 km from it.

Natural Earth's marine areas (seas, gulfs, bays, as named outlines) say which
sea a river mouth is on.
"""

from __future__ import annotations

import numpy as np

from . import lakes, names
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


SEA_SEARCH_KM = (0.0, 5.0, 15.0, 30.0)


def load_seas(zip_path: str) -> list[lakes.NamedOutline]:
    """Named seas, gulfs and bays from Natural Earth's marine areas archive, by their English names."""
    from . import shapefile

    seas = []
    for feature in shapefile.read_zip(zip_path):
        name = feature.attributes.get("name_en") or feature.attributes.get("name")
        if name and feature.parts:
            seas.append(lakes.NamedOutline(name, False, feature.parts))
    return seas


def sea_names(net: Network, at_sea: np.ndarray, seas: list[lakes.NamedOutline]) -> tuple[list[str], np.ndarray]:
    """The sea each river mouth is on: (names, index per reach or -1).

    A mouth usually lies just inland of the drawn sea, so the search widens in
    rings around it (the distances in `SEA_SEARCH_KM`, eight directions each)
    and stops at the first ring that touches a sea; the sea most of that
    ring's points are in wins.
    """
    found: list[str] = []
    index = np.full(len(net), -1, dtype=np.int32)
    mouths = np.flatnonzero(at_sea)
    if len(mouths) == 0 or not seas:
        return found, index
    ends = net.coords[net.offsets[mouths + 1] - 1] / COORD_SCALE
    angles = np.arange(8) * np.pi / 4
    for reach, (lon, lat) in zip(mouths.tolist(), ends.tolist()):
        for radius in SEA_SEARCH_KM:
            if radius == 0:
                points = np.array([(lon, lat)])
            else:
                step = radius / names.KM_PER_DEGREE
                points = np.stack([lon + step * np.cos(angles) / np.cos(np.radians(lat)), lat + step * np.sin(angles)], axis=1)
            hits = lakes.outline_at(seas, points)
            hits = hits[hits >= 0]
            if len(hits):
                name = seas[int(np.bincount(hits).argmax())].name
                if name not in found:
                    found.append(name)
                index[reach] = found.index(name)
                break
    return found, index
