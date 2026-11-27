"""River network of one GEOGLOWS region: reaches, downstream links and geometry.

Reaches are stored as parallel numpy arrays indexed by position. Geometry is a
single (N, 2) array of longitude/latitude in 1e-7 degree integers, with
`offsets[i]:offsets[i + 1]` giving the vertices of reach `i`, ordered upstream
to downstream.

In the source, each geometry is a MultiLineString whose parts run downstream to
upstream. A reach of the lowest order has extra parts: the headwater streams
that meet at its upstream end. Here the main channel becomes the reach's own
geometry and the headwater parts are kept separately as "branches", all
reversed to run upstream to downstream.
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
    branch_parent: np.ndarray  # int64 index of the reach each branch flows into
    branch_offsets: np.ndarray  # int64, len = branches + 1
    branch_coords: np.ndarray  # int32 (vertices, 2)

    def __len__(self) -> int:
        return len(self.linkno)

    def reach_lonlat(self, index: int) -> np.ndarray:
        return self.coords[self.offsets[index] : self.offsets[index + 1]] / COORD_SCALE

    def branch_lonlat(self, branch: int) -> np.ndarray:
        return self.branch_coords[self.branch_offsets[branch] : self.branch_offsets[branch + 1]] / COORD_SCALE

    def branches_of(self, index: int) -> np.ndarray:
        """Indexes of the headwater branches that flow into a reach."""
        low = np.searchsorted(self.branch_parent, index, side="left")
        high = np.searchsorted(self.branch_parent, index, side="right")
        return np.arange(low, high)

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

        Headwater branches count as part of the reach they flow into. Brute
        force over vertices in a window; fine for a pipeline tool.
        """
        qlon, qlat = int(lon * COORD_SCALE), int(lat * COORD_SCALE)
        window = int(search_deg * COORD_SCALE)
        best: tuple[float, int] | None = None
        for coords, offsets, owner in (
            (self.coords, self.offsets, None),
            (self.branch_coords, self.branch_offsets, self.branch_parent),
        ):
            lons, lats = coords[:, 0], coords[:, 1]
            candidates = np.flatnonzero((np.abs(lons - qlon) < window) & (np.abs(lats - qlat) < window))
            if candidates.size == 0:
                continue
            dlon = (lons[candidates] - qlon) / COORD_SCALE * np.cos(np.radians(lat))
            dlat = (lats[candidates] - qlat) / COORD_SCALE
            dist2 = dlon * dlon + dlat * dlat
            nearest = int(np.argmin(dist2))
            line = int(np.searchsorted(offsets, int(candidates[nearest]), side="right") - 1)
            km = float(np.sqrt(dist2[nearest]) * 111.195)
            if best is None or km < best[0]:
                best = (km, line if owner is None else int(owner[line]))
        if best is None:
            raise LookupError(f"no reach within {search_deg} degrees of ({lon}, {lat})")
        return best[1], best[0]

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


def split_parts(parts: list[np.ndarray]) -> tuple[np.ndarray, list[np.ndarray]]:
    """Split a reach's parts into (main channel, headwater branches).

    Parts arrive running downstream to upstream, and form a small tree: a part
    continues upstream into the parts that start where it ends. A single
    continuation is the same channel and is joined on. Two or more are the
    headwater streams that meet there; each becomes a branch.

    Everything is returned reversed, so it runs upstream to downstream, and
    every branch ends where the main channel starts.
    """
    if len(parts) == 1:
        return parts[0][::-1], []
    starts: dict[tuple, list[int]] = {}
    for i, part in enumerate(parts):
        starts.setdefault(tuple(part[0]), []).append(i)
    upstream_ends = {tuple(part[-1]) for part in parts}
    roots = [i for i, part in enumerate(parts) if tuple(part[0]) not in upstream_ends]
    root = roots[0] if len(roots) == 1 else max(range(len(parts)), key=lambda i: len(parts[i]))

    used = {root}

    def extend(index: int) -> tuple[np.ndarray, list[int]]:
        """Follow single continuations upstream; return the joined line and any fork."""
        line = parts[index]
        while True:
            children = [c for c in starts.get(tuple(line[-1]), []) if c not in used]
            if len(children) != 1:
                return line, children
            used.add(children[0])
            line = np.concatenate([line, parts[children[0]][1:]])

    main, fork = extend(root)
    branches = []
    pending = [(child, None) for child in fork]
    while pending:
        index, tail = pending.pop()
        used.add(index)
        line, children = extend(index)
        # A stream joining a branch (rare) carries the rest of that branch with it,
        # so it too ends where the main channel starts.
        full = line[::-1] if tail is None else np.concatenate([line[::-1], tail[1:]])
        branches.append(full)
        pending.extend((child, full) for child in children)
    # Parts not connected to the tree at all are kept as branches as they are.
    branches.extend(parts[i][::-1] for i in range(len(parts)) if i not in used)
    return main[::-1], branches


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
    branch_chunks: list[np.ndarray] = []
    branch_parent: list[int] = []
    branch_offsets = [0]
    total = 0

    def to_units(xy: np.ndarray) -> np.ndarray:
        lonlat = gpkg.mercator_to_lonlat(xy) if srs == 3857 else xy
        return np.round(lonlat * COORD_SCALE).astype(np.int32)

    rows = db.execute(
        f'select "{geom}", LINKNO, DSLINKNO, strmOrder, LengthGeodesicMeters, DSContArea '
        f'from "{table}" order by LINKNO'
    )
    for i, (blob, link, ds, strahler, length, ds_area) in enumerate(rows):
        main, branches = split_parts([to_units(part) for part in gpkg.decode_lines(blob)])
        chunks.append(main)
        total += len(main)
        offsets[i + 1] = total
        for branch in branches:
            branch_chunks.append(branch)
            branch_parent.append(i)
            branch_offsets.append(branch_offsets[-1] + len(branch))
        linkno[i], ds_linkno[i], order[i] = link, ds, strahler
        length_m[i] = length or 0.0
        area[i] = (ds_area or 0.0) / 1e6
    db.close()

    position = np.searchsorted(linkno, ds_linkno)
    position[position >= count] = 0
    found = linkno[position] == ds_linkno
    downstream = np.where(found, position, NO_LINK).astype(np.int64)

    return Network(
        linkno, downstream, ds_linkno, order, length_m, area, offsets, np.concatenate(chunks),
        np.array(branch_parent, dtype=np.int64),
        np.array(branch_offsets, dtype=np.int64),
        np.concatenate(branch_chunks) if branch_chunks else np.empty((0, 2), dtype=np.int32),
    )


def load_cached(gpkg_path: str) -> Network:
    """Load a streams file, keeping a .npz copy beside it for fast reloads."""
    cache = gpkg_path + ".v3.npz"
    if os.path.exists(cache) and os.path.getmtime(cache) >= os.path.getmtime(gpkg_path):
        with np.load(cache) as data:
            return Network(**{name: data[name] for name in data.files})
    network = load_streams(gpkg_path)
    np.savez(cache, **network.__dict__)
    return network
