"""Lakes of one GEOGLOWS region: which reaches run through a lake, and which journeys end in one.

The companion file `lakes_NNN.gpkg` has one row per lake: its outline, the
reach that leaves it (`LINKNO`), whether it is an inland lake with no outflow
to the sea (`endorheic`), and the reaches that feed it (`inlets`, which can
list reaches that are not in the streams file). It has no names; `name_lakes`
takes them from Natural Earth's named lake outlines, then from gazetteer points.

A reach is "in" a lake when it lies on the way from one of the lake's inlets to
its outlet and its middle is inside the outline. The network's channels through
a lake are not real rivers: they are where the lake bed's valley used to be.
"""

from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np

from . import gpkg
from .network import COORD_SCALE, Network

NO_LAKE = -1

# How a journey ends, stored per reach for the last reach of a network.
ENDING_UNKNOWN = 0
ENDING_INLAND_LAKE = 1
ENDING_OCEAN = 2
ENDING_DRY_SINK = 3  # a basin with no outflow and no lake


@dataclass
class Lake:
    outlet: int  # reach id
    endorheic: bool
    inlets: list[int]  # reach ids
    rings: list[np.ndarray]  # every ring of the outline, (n, 2) lon/lat degrees; holes are islands
    # The same rings grouped by polygon. One row of the file can hold several
    # separate water bodies, such as a chain of reservoirs.
    polygons: list[list[np.ndarray]] = field(default_factory=list)

    def __post_init__(self):
        if not self.polygons:
            self.polygons = [self.rings]

    def contains(self, lon: float, lat: float) -> bool:
        """Even-odd test over all rings, so islands are outside."""
        inside = False
        for ring in self.rings:
            x1, y1, x2, y2 = ring[:-1, 0], ring[:-1, 1], ring[1:, 0], ring[1:, 1]
            straddles = (y1 > lat) != (y2 > lat)
            crossing = x1 + (lat - y1) * (x2 - x1) / np.where(y2 != y1, y2 - y1, 1.0)
            inside ^= bool(np.count_nonzero(straddles & (lon < crossing)) % 2)
        return inside

    def polygon_at(self, lon: float, lat: float) -> int:
        """Which polygon holds a point, or -1."""
        for number, rings in enumerate(self.polygons):
            if Lake(self.outlet, self.endorheic, [], rings).contains(lon, lat):
                return number
        return -1


def load_lakes(path: str) -> list[Lake]:
    """Read a GEOGLOWS `lakes_NNN.gpkg` file."""
    db = gpkg.connect(path)
    (table, srs), = gpkg.feature_tables(db)
    geom = gpkg.geometry_column(db, table)
    lakes = []
    for blob, outlet, endorheic, inlets in db.execute(f'select "{geom}", LINKNO, endorheic, inlets from "{table}"'):
        polygons = gpkg.decode_polygons(blob)
        if srs == 3857:
            polygons = [[gpkg.mercator_to_lonlat(ring) for ring in polygon] for polygon in polygons]
        ids = [int(part) for part in (inlets or "").split(",") if part.strip()]
        lakes.append(Lake(int(outlet), bool(endorheic), ids, [ring for polygon in polygons for ring in polygon], polygons))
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


def endings(net: Network, lakes: list[Lake], lake_of: np.ndarray, at_sea: np.ndarray | None = None) -> np.ndarray:
    """ENDING_ value for every reach: set only on the last reach of a network.

    `at_sea` (bool per reach, from `coast.reaches_the_sea`) marks the networks
    that end at the coast. Of the others, a network that ends inside a lake
    ends in an inland lake, whatever the file's `endorheic` column says: the
    water goes no further. What is left ends in a dry basin. Without `at_sea`
    only inland lakes are known.
    """
    last = (net.downstream < 0) & (net.downstream_linkno <= 0)
    kinds = np.zeros(len(net), dtype=np.uint8)
    if at_sea is not None:
        kinds[last] = ENDING_DRY_SINK
    kinds[last & (lake_of != NO_LAKE)] = ENDING_INLAND_LAKE
    if at_sea is not None:
        kinds[last & at_sea] = ENDING_OCEAN
    return kinds


@dataclass
class LakeNames:
    names: list[str]
    index: np.ndarray  # int32 per reach into `names`, or -1
    reservoir: np.ndarray  # bool per reach: the lake it runs through is a reservoir


def _middle(net: Network, reach: int) -> tuple[float, float]:
    first, last = int(net.offsets[reach]), int(net.offsets[reach + 1]) - 1
    lon, lat = net.coords[(first + last) // 2] / COORD_SCALE
    return float(lon), float(lat)


def choose_name(candidates: list[tuple[str, int, bool]]) -> tuple[str, bool] | None:
    """Pick a water body's name from the gazetteer points inside its outline.

    Each candidate is (name, alternate name count, is a reservoir). Points with
    the same name count once. A lone candidate wins. Among several, one wins
    only if it has at least twice the alternate names of every other: a big
    lake's outline also holds drowned ponds and side reservoirs, and a chain of
    reservoirs drawn as one outline has several well-known names, none of which
    is right for all of it.
    """
    merged: dict[str, tuple[int, bool]] = {}
    for name, alternates, reservoir in candidates:
        count, was_reservoir = merged.get(name, (0, False))
        merged[name] = (max(count, alternates), was_reservoir or reservoir)
    ranked = sorted(merged.items(), key=lambda item: -item[1][0])
    if not ranked:
        return None
    if len(ranked) > 1 and (ranked[0][1][0] == 0 or ranked[0][1][0] < 2 * ranked[1][1][0]):
        return None
    return ranked[0][0], ranked[0][1][1]


@dataclass
class NamedOutline:
    """A named lake drawn by another source (Natural Earth)."""

    name: str
    reservoir: bool
    rings: list[np.ndarray]  # (n, 2) lon/lat degrees

    def __post_init__(self):
        points = np.concatenate(self.rings)
        self.west, self.south = points.min(axis=0)
        self.east, self.north = points.max(axis=0)


def load_named_outlines(zip_paths: list[str]) -> list[NamedOutline]:
    """Named lakes and reservoirs from Natural Earth lake shapefile archives."""
    from . import shapefile

    outlines = []
    for path in zip_paths:
        for feature in shapefile.read_zip(path):
            name = feature.attributes.get("name")
            if name and feature.parts:
                outlines.append(NamedOutline(name, feature.attributes.get("featurecla") == "Reservoir", feature.parts))
    return outlines


def outline_at(outlines: list[NamedOutline], points: np.ndarray) -> np.ndarray:
    """For every point (lon, lat), the index of the outline that holds it, or -1."""
    found = np.full(len(points), -1, dtype=np.int32)
    for number, outline in enumerate(outlines):
        near = np.flatnonzero(
            (found < 0) & (points[:, 0] >= outline.west) & (points[:, 0] <= outline.east)
            & (points[:, 1] >= outline.south) & (points[:, 1] <= outline.north)
        )
        if len(near):
            body = Lake(0, False, [], outline.rings)
            inside = [i for i in near.tolist() if body.contains(float(points[i, 0]), float(points[i, 1]))]
            found[inside] = number
    return found


def name_lakes(
    net: Network, lakes: list[Lake], lake_of: np.ndarray,
    point_lonlat: np.ndarray, point_names: list[str], point_alternates: np.ndarray, point_is_reservoir: np.ndarray,
    outlines: list[NamedOutline] | None = None,
) -> tuple[LakeNames, dict[str, int]]:
    """Give the reaches in each lake the lake's name.

    Each polygon of a lake is a water body named on its own, and only those
    with a reach in them are looked at.

    Named outlines come first: a reach whose middle lies inside one takes its
    name, so a chain of reservoirs drawn here as one water body still gets
    each reservoir's name. The body's other reaches take the name too when
    all the named ones agree (the outlines are coarse and miss narrow arms).

    A water body that no outline names is named from the gazetteer's lake and
    reservoir points inside it, by `choose_name`.
    """
    names: list[str] = []
    position: dict[str, int] = {}
    index = np.full(len(net), -1, dtype=np.int32)
    reservoir = np.zeros(len(net), dtype=bool)
    stats = {"water_bodies": 0, "named_from_outlines": 0, "named_from_points": 0, "reaches_in_named_lakes": 0}

    def give(reaches: list[int], name: str, is_reservoir: bool) -> None:
        if name not in position:
            position[name] = len(names)
            names.append(name)
        index[reaches] = position[name]
        reservoir[reaches] = is_reservoir

    in_lake = np.flatnonzero(lake_of != NO_LAKE)
    outline_of = np.full(len(net), -1, dtype=np.int32)
    if outlines and len(in_lake):
        outline_of[in_lake] = outline_at(outlines, np.array([_middle(net, int(reach)) for reach in in_lake]))

    order = np.argsort(lake_of, kind="stable")
    starts = np.searchsorted(lake_of[order], np.arange(len(lakes) + 1))
    for number, lake in enumerate(lakes):
        reaches = order[starts[number] : starts[number + 1]].tolist()
        by_polygon: dict[int, list[int]] = {}
        for reach in reaches:
            by_polygon.setdefault(lake.polygon_at(*_middle(net, reach)), []).append(reach)
        for polygon, members in by_polygon.items():
            if polygon < 0:
                continue
            stats["water_bodies"] += 1
            drawn = sorted({int(outline_of[reach]) for reach in members} - {-1})
            if drawn:
                for reach in members:
                    if outline_of[reach] >= 0:
                        give([reach], outlines[outline_of[reach]].name, outlines[outline_of[reach]].reservoir)
                if len({outlines[at].name for at in drawn}) == 1:
                    give(members, outlines[drawn[0]].name, outlines[drawn[0]].reservoir)
                stats["named_from_outlines"] += 1
                continue
            rings = lake.polygons[polygon]
            body = Lake(lake.outlet, lake.endorheic, [], rings)
            west, south = rings[0].min(axis=0)
            east, north = rings[0].max(axis=0)
            near = np.flatnonzero(
                (point_lonlat[:, 0] >= west) & (point_lonlat[:, 0] <= east)
                & (point_lonlat[:, 1] >= south) & (point_lonlat[:, 1] <= north)
            )
            inside = [i for i in near.tolist() if body.contains(float(point_lonlat[i, 0]), float(point_lonlat[i, 1]))]
            chosen = choose_name([(point_names[i], int(point_alternates[i]), bool(point_is_reservoir[i])) for i in inside])
            if chosen is not None:
                give(members, *chosen)
                stats["named_from_points"] += 1
    stats["reaches_in_named_lakes"] = int((index >= 0).sum())
    return LakeNames(names, index, reservoir), stats
