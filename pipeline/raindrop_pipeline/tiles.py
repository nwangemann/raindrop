"""Write a region as one-degree tiles plus a trunk file, and trace over them.

`TileTracer` is the reference for the app's tracer: it reads only the published
files, never the source network.
"""

from __future__ import annotations

import math
import os

import numpy as np

from . import container, encode
from .container import KIND_TILE, KIND_TRUNK, NO_DOWNSTREAM, QUANTUM, Reaches
from .network import COORD_SCALE, NO_LINK, Network

TOLERANCE_M = 60.0
TRUNK_MIN_ORDER = 6
UNITS_PER_DEGREE = round(1 / QUANTUM)
KM_PER_DEGREE = 111.195


def _simplify_all(coords: np.ndarray, offsets: np.ndarray, tolerance_m: float) -> list[np.ndarray]:
    tolerance_units = tolerance_m / (KM_PER_DEGREE * 1000) / QUANTUM
    scale = COORD_SCALE * QUANTUM
    lines = []
    for index in range(len(offsets) - 1):
        pts = np.round(coords[offsets[index] : offsets[index + 1]] / scale).astype(np.int64)
        lines.append(encode.simplify(pts, tolerance_units))
    return lines


def simplified_lines(net: Network, tolerance_m: float = TOLERANCE_M) -> list[np.ndarray]:
    """Quantize every reach's main channel to coordinate units and simplify it."""
    return _simplify_all(net.coords, net.offsets, tolerance_m)


def simplified_branches(net: Network, tolerance_m: float = TOLERANCE_M) -> list[np.ndarray]:
    return _simplify_all(net.branch_coords, net.branch_offsets, tolerance_m)


def cells_touched(line: np.ndarray) -> set[tuple[int, int]]:
    """Every one-degree cell a polyline (coordinate units) passes through."""
    cells = {(int(x), int(y)) for x, y in (line // UNITS_PER_DEGREE).tolist()}
    if len(cells) == 1:
        return cells
    # The line changes cell somewhere: sample its segments so that a corner
    # clipped between two vertices is not missed.
    step = UNITS_PER_DEGREE // 200
    for a, b in zip(line[:-1], line[1:]):
        if tuple((a // UNITS_PER_DEGREE).tolist()) == tuple((b // UNITS_PER_DEGREE).tolist()):
            continue
        count = int(max(abs(b - a).max() // step, 1))
        samples = a + np.outer(np.arange(1, count) / count, b - a)
        cells.update((int(x), int(y)) for x, y in (np.floor(samples) // UNITS_PER_DEGREE).tolist())
    return cells


def tile_of(lon_units: int, lat_units: int) -> tuple[int, int]:
    """The one-degree cell (integer degrees of its south-west corner) of a point."""
    return lon_units // UNITS_PER_DEGREE, lat_units // UNITS_PER_DEGREE


def tile_path(root: str, tile: tuple[int, int]) -> str:
    return os.path.join(root, "tiles", str(tile[0]), f"{tile[1]}.bin")


def trunk_path(root: str, region: int) -> str:
    return os.path.join(root, "trunk", f"{region}.bin")


def _subset(net: Network, lines, branch_lines, indexes: np.ndarray, kind: int, region: int, origin, marks: dict) -> Reaches:
    downstream = np.where(
        net.downstream[indexes] == NO_LINK,
        np.where(net.downstream_linkno[indexes] > 0, net.downstream_linkno[indexes], NO_DOWNSTREAM),
        net.linkno[np.maximum(net.downstream[indexes], 0)],
    )
    branches = []
    if branch_lines is not None:
        for position, index in enumerate(indexes.tolist()):
            branches.extend((position, branch_lines[b]) for b in net.branches_of(index).tolist())
    return Reaches(
        kind=kind,
        regions=[region],
        origin=origin,
        ids=net.linkno[indexes],
        downstream=downstream,
        orders=net.order[indexes].astype(np.uint8),
        lengths_m=np.round(net.length_m[indexes]).astype(np.int64),
        lines=[lines[i] for i in indexes.tolist()],
        branches=branches,
        names=marks.get("names") or [],
        **{key: marks[key][indexes] for key in ("in_lake", "ending", "name_index", "reservoir", "ending_name_index") if marks.get(key) is not None},
    )


def write_region(
    net: Network, region: int, root: str, in_lake: np.ndarray | None = None, ending: np.ndarray | None = None,
    names: list[str] | None = None, name_index: np.ndarray | None = None, reservoir: np.ndarray | None = None,
    ending_name_index: np.ndarray | None = None,
) -> dict:
    """Write all tiles and the trunk for one region. Returns size statistics.

    A reach, with its branches, goes into every tile that any of them touches.
    So the reaches near a point are all in that point's own tile, and the next
    reach downstream is always in the tile where the current one ends.

    A tile that already exists under `root` keeps the reaches other regions
    put there; this region's reaches in it are replaced. So regions can be
    built into one folder in any order, and rebuilt.

    `in_lake` (bool per reach) and `ending` (a `lakes.ENDING_` value per
    reach) are stored with each reach when given. So are names (`name_index`
    per reach into `names`, or `container.NO_NAME`) and `reservoir` (bool per
    reach, for reaches in a lake) and `ending_name_index` (the sea a network
    ends in, per reach into `names`). Each file holds only the names it uses.
    """
    marks = {"in_lake": in_lake, "ending": ending, "names": names, "name_index": name_index, "reservoir": reservoir,
             "ending_name_index": ending_name_index}
    lines = simplified_lines(net)
    branch_lines = simplified_branches(net)
    members: dict[tuple[int, int], list[int]] = {}
    for index, line in enumerate(lines):
        cells = cells_touched(line)
        for branch in net.branches_of(index).tolist():
            cells |= cells_touched(branch_lines[branch])
        for cell in cells:
            members.setdefault(cell, []).append(index)

    sizes = []
    shared = 0
    for tile, indexes in members.items():
        origin = (tile[0] * UNITS_PER_DEGREE, tile[1] * UNITS_PER_DEGREE)
        reaches = _subset(net, lines, branch_lines, np.array(indexes), KIND_TILE, region, origin, marks)
        path = tile_path(root, tile)
        if os.path.exists(path):
            with open(path, "rb") as handle:
                existing = container.read(handle.read())
            others = np.array(existing.regions)[existing.region_index] != region
            if others.any():
                reaches = container.merge(container.select(existing, others), reaches)
                shared += 1
        data = container.write(reaches)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(data)
        sizes.append(len(data))

    trunk_indexes = np.flatnonzero(net.order >= TRUNK_MIN_ORDER)
    starts = np.array([lines[i][0] for i in trunk_indexes.tolist()])
    origin = tuple(int(v) for v in starts.min(axis=0))
    trunk = container.write(_subset(net, lines, None, trunk_indexes, KIND_TRUNK, region, origin, marks))
    os.makedirs(os.path.dirname(trunk_path(root, region)), exist_ok=True)
    with open(trunk_path(root, region), "wb") as handle:
        handle.write(trunk)
    return {
        "tiles": len(sizes),
        "tiles_shared_with_other_regions": shared,
        "tile_bytes_total": int(sum(sizes)),
        "tile_bytes_median": int(np.median(sizes)),
        "tile_bytes_max": int(max(sizes)),
        "trunk_reaches": int(len(trunk_indexes)),
        "trunk_bytes": len(trunk),
    }


def _segment_distance_km(line: np.ndarray, lon: float, lat: float) -> float:
    """Distance from a point (degrees) to a polyline (coordinate units)."""
    pts = line * QUANTUM
    x = (pts[:, 0] - lon) * math.cos(math.radians(lat))
    y = pts[:, 1] - lat
    if len(pts) == 1:
        return float(math.hypot(x[0], y[0]) * KM_PER_DEGREE)
    ax, ay, bx, by = x[:-1], y[:-1], x[1:], y[1:]
    dx, dy = bx - ax, by - ay
    denom = dx * dx + dy * dy
    t = np.clip(np.where(denom > 0, -(ax * dx + ay * dy) / np.where(denom > 0, denom, 1), 0), 0, 1)
    px, py = ax + t * dx, ay + t * dy
    return float(np.sqrt(np.min(px * px + py * py)) * KM_PER_DEGREE)


class TileTracer:
    """Snap and trace using only tile and trunk files."""

    def __init__(self, root: str):
        self.root = root
        self.tiles: dict[tuple[int, int], Reaches | None] = {}
        self.trunks: dict[int, Reaches] = {}
        self.fetched: list[str] = []  # every file read, in order; a proxy for network requests

    def _tile(self, tile: tuple[int, int]) -> Reaches | None:
        if tile not in self.tiles:
            path = tile_path(self.root, tile)
            if os.path.exists(path):
                with open(path, "rb") as handle:
                    self.tiles[tile] = container.read(handle.read())
                self.fetched.append(os.path.relpath(path, self.root))
            else:
                self.tiles[tile] = None
        return self.tiles[tile]

    def _trunk(self, region: int) -> Reaches:
        if region not in self.trunks:
            path = trunk_path(self.root, region)
            with open(path, "rb") as handle:
                self.trunks[region] = container.read(handle.read())
            self.fetched.append(os.path.relpath(path, self.root))
        return self.trunks[region]

    def snap(self, lon: float, lat: float) -> tuple[int, float, Reaches, np.ndarray | None]:
        """Nearest stream to a point.

        Returns (reach id, distance km, the tile holding it, branch line). The
        branch line is set when the nearest stream is a headwater branch of
        the reach, and is the first leg of the journey.

        The point's own tile holds every reach passing through it, so a
        neighbouring tile is read only if its edge is nearer than the best
        match so far.
        """
        home = (math.floor(lon), math.floor(lat))
        best: tuple[float, int, Reaches, np.ndarray | None] | None = None
        neighbours = sorted(
            ((dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)), key=lambda d: abs(d[0]) + abs(d[1])
        )
        for dx, dy in neighbours:
            edge_lon = 0.0 if dx == 0 else (lon - home[0] if dx < 0 else home[0] + 1 - lon)
            edge_lat = 0.0 if dy == 0 else (lat - home[1] if dy < 0 else home[1] + 1 - lat)
            edge_km = math.hypot(edge_lon * math.cos(math.radians(lat)), edge_lat) * KM_PER_DEGREE
            if best is not None and edge_km >= best[0]:
                continue
            tile = self._tile((home[0] + dx, home[1] + dy))
            if tile is None:
                continue
            for position, line in enumerate(tile.lines):
                km = _segment_distance_km(line, lon, lat)
                if best is None or km < best[0]:
                    best = (km, int(tile.ids[position]), tile, None)
            for position, line in tile.branches:
                km = _segment_distance_km(line, lon, lat)
                if best is None or km < best[0]:
                    best = (km, int(tile.ids[position]), tile, line)
        if best is None:
            raise LookupError(f"no river data near ({lon}, {lat})")
        return best[1], best[0], best[2], best[3]

    def trace(self, reach_id: int, tile: Reaches, details: list | None = None) -> list[tuple[int, int, int, np.ndarray]]:
        """Follow a reach downstream. Returns (id, order, length m, line) per reach.

        If `details` is a list, (in lake, ending, name, reservoir, ending name) is appended to it for each reach.
        """
        path = []
        source, position = tile, tile.index_of(reach_id)
        if position < 0:
            raise LookupError(f"reach {reach_id} is not in the starting tile")
        seen = set()
        while True:
            current = int(source.ids[position])
            if current in seen:
                raise ValueError(f"cycle at reach {current}")
            seen.add(current)
            line = source.lines[position]
            path.append((current, int(source.orders[position]), int(source.lengths_m[position]), line))
            if details is not None:
                details.append(
                    (bool(source.in_lake[position]), int(source.ending[position]), source.name_of(position), bool(source.reservoir[position]),
                     source.ending_name_of(position))
                )
            nxt = int(source.downstream[position])
            if nxt == NO_DOWNSTREAM:
                return path
            source, position = self._locate(nxt, source, position, line[-1])

    def _locate(self, reach_id: int, current: Reaches, from_position: int, end_point: np.ndarray) -> tuple[Reaches, int]:
        """Find the file holding a downstream reach, cheapest source first."""
        # 1. The file we are already in.
        position = current.index_of(reach_id)
        if position >= 0:
            if current.kind == KIND_TRUNK or current.orders[position] < TRUNK_MIN_ORDER:
                return current, position
            # Big enough to be in the trunk: continue there, so no more tiles are needed.
        # 2. The trunk of the region we are in. Nearly every journey needs it, so it is
        #    tried before another tile. No reach in the regions built so far flows into another region.
        region = current.region_of(from_position)
        trunk_position = self._trunk(region).index_of(reach_id)
        if trunk_position >= 0:
            return self._trunk(region), trunk_position
        if position >= 0:
            return current, position
        # 3. The tile where the previous reach ended (the next one starts there),
        #    then its neighbours in case quantization moved the point across an edge.
        home = tile_of(int(end_point[0]), int(end_point[1]))
        offsets = sorted(((dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)), key=lambda d: abs(d[0]) + abs(d[1]))
        for dx, dy in offsets:
            tile = self._tile((home[0] + dx, home[1] + dy))
            if tile is not None and tile.index_of(reach_id) >= 0:
                return tile, tile.index_of(reach_id)
        raise LookupError(f"downstream reach {reach_id} not found")
