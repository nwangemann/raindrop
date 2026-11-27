"""Lakes of one GEOGLOWS region: which reaches run through a lake, and which journeys end in one.

The companion file `lakes_NNN.gpkg` has one row per lake: its outline, the
reach that leaves it (`LINKNO`), whether it is an inland lake with no outflow
to the sea (`endorheic`), and the reaches that feed it (`inlets`, which can
list reaches that are not in the streams file). It has no names.

A reach is "in" a lake when it lies on the way from one of the lake's inlets to
its outlet and its middle is inside the outline. The network's channels through
a lake are not real rivers: they are where the lake bed's valley used to be.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from . import gpkg
from .network import COORD_SCALE, Network

NO_LAKE = -1

# How a journey ends, stored per reach for the last reach of a network.
ENDING_UNKNOWN = 0
ENDING_INLAND_LAKE = 1
ENDING_OCEAN = 2  # reserved: needs a coastline
ENDING_DRY_SINK = 3  # reserved: needs a coastline


@dataclass
class Lake:
    outlet: int  # reach id
    endorheic: bool
    inlets: list[int]  # reach ids
    rings: list[np.ndarray]  # every ring of the outline, (n, 2) lon/lat degrees; holes are islands

    def contains(self, lon: float, lat: float) -> bool:
        """Even-odd test over all rings, so islands are outside."""
        inside = False
        for ring in self.rings:
            x1, y1, x2, y2 = ring[:-1, 0], ring[:-1, 1], ring[1:, 0], ring[1:, 1]
            straddles = (y1 > lat) != (y2 > lat)
            crossing = x1 + (lat - y1) * (x2 - x1) / np.where(y2 != y1, y2 - y1, 1.0)
            inside ^= bool(np.count_nonzero(straddles & (lon < crossing)) % 2)
        return inside


def load_lakes(path: str) -> list[Lake]:
    """Read a GEOGLOWS `lakes_NNN.gpkg` file."""
    db = gpkg.connect(path)
    (table, srs), = gpkg.feature_tables(db)
    geom = gpkg.geometry_column(db, table)
    lakes = []
    for blob, outlet, endorheic, inlets in db.execute(f'select "{geom}", LINKNO, endorheic, inlets from "{table}"'):
        rings = [ring for polygon in gpkg.decode_polygons(blob) for ring in polygon]
        if srs == 3857:
            rings = [gpkg.mercator_to_lonlat(ring) for ring in rings]
        ids = [int(part) for part in (inlets or "").split(",") if part.strip()]
        lakes.append(Lake(int(outlet), bool(endorheic), ids, rings))
    db.close()
    return lakes


def reaches_in_lakes(net: Network, lakes: list[Lake]) -> np.ndarray:
    """For every reach, the index of the lake it runs through, or NO_LAKE."""
    lake_of = np.full(len(net), NO_LAKE, dtype=np.int32)

    def position(reach_id: int) -> int:
        at = int(np.searchsorted(net.linkno, reach_id))
        return at if at < len(net) and net.linkno[at] == reach_id else -1

    for number, lake in enumerate(lakes):
        outlet = position(lake.outlet)
        if outlet < 0:
            continue
        on_the_way = {outlet}
        for inlet in lake.inlets:
            current = position(inlet)
            path = []
            while current >= 0 and current not in on_the_way and len(path) < 10_000:
                path.append(current)
                current = int(net.downstream[current])
            if current in on_the_way:  # otherwise this inlet does not drain to the lake's outlet
                on_the_way.update(path)
        for reach in on_the_way:
            first, last = int(net.offsets[reach]), int(net.offsets[reach + 1]) - 1
            lon, lat = net.coords[(first + last) // 2] / COORD_SCALE
            if lake.contains(float(lon), float(lat)):
                lake_of[reach] = number
    return lake_of


def endings(net: Network, lakes: list[Lake], lake_of: np.ndarray) -> np.ndarray:
    """ENDING_ value for every reach: set only on the last reach of a network.

    A network that ends inside a lake ends in an inland lake, whatever the
    file's `endorheic` column says: the water goes no further. Other endings
    (the sea, or a dry basin) cannot be told apart without a coastline.
    """
    kinds = np.zeros(len(net), dtype=np.uint8)
    kinds[(net.downstream < 0) & (net.downstream_linkno <= 0) & (lake_of != NO_LAKE)] = ENDING_INLAND_LAKE
    return kinds
