"""River network of one GEOGLOWS region: reaches, downstream links and geometry.

Reaches are stored as parallel numpy arrays indexed by position. Geometry is a
single (N, 2) array of longitude/latitude in 1e-7 degree integers, with
`offsets[i]:offsets[i + 1]` giving the vertices of reach `i`, ordered upstream
to downstream.
"""

from __future__ import annotations

import os
from dataclasses import dataclass

import numpy as np

from . import gpkg

COORD_SCALE = 1e7
NO_LINK = -1


@dataclass
class Network:
    linkno: np.ndarray  # int64, GEOGLOWS reach id
    downstream: np.ndarray  # int64 index of the next reach, or NO_LINK
    downstream_linkno: np.ndarray  # int64 id as given in the source (may leave the region)
    order: np.ndarray  # int16 Strahler order
    length_m: np.ndarray  # float32
    area_km2: np.ndarray  # float32 contributing area at the downstream end
    offsets: np.ndarray  # int64, len = reaches + 1
    coords: np.ndarray  # int32 (vertices, 2): lon, lat in 1e-7 degrees

    def __len__(self) -> int:
        return len(self.linkno)

    def reach_lonlat(self, index: int) -> np.ndarray:
        return self.coords[self.offsets[index] : self.offsets[index + 1]] / COORD_SCALE

    def trace(self, start: int) -> list[int]:
        """Follow downstream links from a reach to the end of the network."""
        path = [start]
        seen = {start}
        current = start
        while True:
            nxt = int(self.downstream[current])
            if nxt == NO_LINK:
                return path
            if nxt in seen:
                raise ValueError(f"cycle at reach {self.linkno[nxt]}")
            path.append(nxt)
            seen.add(nxt)
            current = nxt

    def leaves_region(self, index: int) -> bool:
        """True if the reach flows into a reach that is not in this region."""
        return self.downstream[index] == NO_LINK and self.downstream_linkno[index] > 0

    def nearest_reach(self, lon: float, lat: float, search_deg: float = 0.5) -> tuple[int, float]:
        """Return (reach index, distance in km) of the reach nearest a point.

        Brute force over vertices in a window; fine for a pipeline tool.
        """
        qlon, qlat = int(lon * COORD_SCALE), int(lat * COORD_SCALE)
        window = int(search_deg * COORD_SCALE)
        lons, lats = self.coords[:, 0], self.coords[:, 1]
        mask = (np.abs(lons - qlon) < window) & (np.abs(lats - qlat) < window)
        candidates = np.flatnonzero(mask)
        if candidates.size == 0:
            raise LookupError(f"no reach within {search_deg} degrees of ({lon}, {lat})")
        dlon = (lons[candidates] - qlon) / COORD_SCALE * np.cos(np.radians(lat))
        dlat = (lats[candidates] - qlat) / COORD_SCALE
        dist2 = dlon * dlon + dlat * dlat
        best = int(np.argmin(dist2))
        vertex = int(candidates[best])
        reach = int(np.searchsorted(self.offsets, vertex, side="right") - 1)
        return reach, float(np.sqrt(dist2[best]) * 111.195)

    def min_distance_km(self, path: list[int], lon: float, lat: float) -> float:
        """Smallest distance from a point to any vertex on a path."""
        best = np.inf
        for index in path:
            pts = self.reach_lonlat(index)
            dlon = (pts[:, 0] - lon) * np.cos(np.radians(lat))
            dlat = pts[:, 1] - lat
            best = min(best, float(np.sqrt(np.min(dlon * dlon + dlat * dlat)) * 111.195))
        return best

    def path_length_km(self, path: list[int]) -> float:
        return float(self.length_m[path].sum() / 1000.0)


def load_streams(path: str) -> Network:
    """Read a GEOGLOWS `streams_NNN.gpkg` file."""
    db = gpkg.connect(path)
    (table, srs), = gpkg.feature_tables(db)
    geom = gpkg.geometry_column(db, table)
    count = db.execute(f'select count(*) from "{table}"').fetchone()[0]

    linkno = np.empty(count, dtype=np.int64)
    ds_linkno = np.empty(count, dtype=np.int64)
    order = np.empty(count, dtype=np.int16)
    length_m = np.empty(count, dtype=np.float32)
    area = np.empty(count, dtype=np.float32)
    offsets = np.zeros(count + 1, dtype=np.int64)
    chunks: list[np.ndarray] = []
    total = 0

    rows = db.execute(
        f'select "{geom}", LINKNO, DSLINKNO, strmOrder, LengthGeodesicMeters, DSContArea '
        f'from "{table}" order by LINKNO'
    )
    for i, (blob, link, ds, strahler, length, ds_area) in enumerate(rows):
        lines = gpkg.decode_lines(blob)
        xy = lines[0] if len(lines) == 1 else np.concatenate(lines)
        lonlat = gpkg.mercator_to_lonlat(xy) if srs == 3857 else xy
        chunks.append(np.round(lonlat * COORD_SCALE).astype(np.int32))
        total += len(xy)
        offsets[i + 1] = total
        linkno[i], ds_linkno[i], order[i] = link, ds, strahler
        length_m[i] = length or 0.0
        area[i] = (ds_area or 0.0) / 1e6
    db.close()

    position = np.searchsorted(linkno, ds_linkno)
    position[position >= count] = 0
    found = linkno[position] == ds_linkno
    downstream = np.where(found, position, NO_LINK).astype(np.int64)

    return Network(linkno, downstream, ds_linkno, order, length_m, area, offsets, np.concatenate(chunks))


def load_cached(gpkg_path: str) -> Network:
    """Load a streams file, keeping a .npz copy beside it for fast reloads."""
    cache = gpkg_path + ".npz"
    if os.path.exists(cache) and os.path.getmtime(cache) >= os.path.getmtime(gpkg_path):
        with np.load(cache) as data:
            return Network(**{name: data[name] for name in data.files})
    network = load_streams(gpkg_path)
    np.savez(cache, **network.__dict__)
    return network
