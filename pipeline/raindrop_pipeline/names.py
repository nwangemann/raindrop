"""Put names on reaches.

Two kinds of source:

- Named lines (Natural Earth river centrelines). A reach takes a line's name
  when it runs along the line: most of the points sampled on it are close to
  the line and heading the same way.
- Named points (a gazetteer). See `match_points`.

Distances treat degrees as flat near each point, which is accurate to well
under a percent at these ranges.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .network import COORD_SCALE, Network

KM_PER_DEGREE = 111.195
CELL_DEGREES = 0.1  # grid used to find nearby line points
NO_NAME = -1


@dataclass
class NamedLines:
    """Named lines as closely spaced points, each with the direction the line runs there."""

    names: list[str]
    points: np.ndarray  # (m, 2) float64: lon, lat in degrees
    directions: np.ndarray  # (m, 2) float64 unit vectors in local km (east, north)
    name_index: np.ndarray  # (m,) int32 into `names`

    def __post_init__(self):
        cells = _cell_keys(self.points)
        self._order = np.argsort(cells, kind="stable")
        self._cells = cells[self._order]


def _cell_keys(points: np.ndarray, dx: int = 0, dy: int = 0) -> np.ndarray:
    cx = np.floor(points[:, 0] / CELL_DEGREES).astype(np.int64) + dx
    cy = np.floor(points[:, 1] / CELL_DEGREES).astype(np.int64) + dy
    return cx * 100_000 + cy


def _unit(vectors: np.ndarray) -> np.ndarray:
    length = np.hypot(vectors[:, 0], vectors[:, 1])
    return vectors / np.where(length > 0, length, 1)[:, None]


def build_lines(lines: list[tuple[str, np.ndarray]], step_km: float = 0.5) -> NamedLines:
    """Index named polylines (lon, lat in degrees), adding points so none are more than `step_km` apart."""
    names: list[str] = []
    lookup: dict[str, int] = {}
    points, directions, owners = [], [], []
    for name, line in lines:
        if len(line) < 2:
            continue
        index = lookup.setdefault(name, len(names))
        if index == len(names):
            names.append(name)
        a, b = line[:-1], line[1:]
        scale = np.stack([np.cos(np.radians((a[:, 1] + b[:, 1]) / 2)), np.ones(len(a))], axis=1) * KM_PER_DEGREE
        delta_km = (b - a) * scale
        pieces = np.maximum(np.ceil(np.hypot(delta_km[:, 0], delta_km[:, 1]) / step_km), 1).astype(np.int64)
        segment = np.repeat(np.arange(len(a)), pieces)
        t = (np.arange(len(segment)) - np.repeat(np.cumsum(pieces) - pieces, pieces)) / pieces[segment]
        points.append(np.vstack([a[segment] + (b - a)[segment] * t[:, None], line[-1:]]))
        unit = _unit(delta_km)
        directions.append(np.vstack([unit[segment], unit[-1:]]))
        owners.append(np.full(len(segment) + 1, index, dtype=np.int32))
    if not points:
        return NamedLines(names, np.empty((0, 2)), np.empty((0, 2)), np.empty(0, dtype=np.int32))
    return NamedLines(names, np.concatenate(points), np.concatenate(directions), np.concatenate(owners))


def nearest_line_point(lines: NamedLines, queries: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """For each query (lon, lat), the nearest line point: (distance km, point index).

    Only the query's grid cell and its eight neighbours are searched, so
    anything within one cell width (about 11 km north to south, less east to
    west away from the equator) is found. A query with no line point that near
    gets an infinite distance and index -1.
    """
    best_km = np.full(len(queries), np.inf)
    best_index = np.full(len(queries), -1, dtype=np.int64)
    if len(lines.points) == 0 or len(queries) == 0:
        return best_km, best_index
    query_cells = _cell_keys(queries)
    by_cell = np.argsort(query_cells, kind="stable")
    cells, starts = np.unique(query_cells[by_cell], return_index=True)
    ends = np.append(starts[1:], len(by_cell))
    neighbours = [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)]
    for cell, start, end in zip(cells.tolist(), starts.tolist(), ends.tolist()):
        candidates = []
        for dx, dy in neighbours:
            key = cell + dx * 100_000 + dy
            low, high = np.searchsorted(lines._cells, key, side="left"), np.searchsorted(lines._cells, key, side="right")
            if high > low:
                candidates.append(lines._order[low:high])
        if not candidates:
            continue
        candidates = np.concatenate(candidates)
        members = by_cell[start:end]
        q = queries[members]
        p = lines.points[candidates]
        dlon = (p[None, :, 0] - q[:, None, 0]) * np.cos(np.radians(q[:, None, 1]))
        dlat = p[None, :, 1] - q[:, None, 1]
        dist2 = dlon * dlon + dlat * dlat
        nearest = np.argmin(dist2, axis=1)
        best_km[members] = np.sqrt(dist2[np.arange(len(members)), nearest]) * KM_PER_DEGREE
        best_index[members] = candidates[nearest]
    return best_km, best_index


SAMPLE_FRACTIONS = (0.1, 0.3, 0.5, 0.7, 0.9)


def reach_samples(net: Network) -> tuple[np.ndarray, np.ndarray]:
    """Points along every reach and its direction there.

    Returns (points, directions), each of shape (reaches, samples, 2): lon and
    lat in degrees, and unit vectors in local km.
    """
    first = net.offsets[:-1]
    last = net.offsets[1:] - 1
    span = (last - first)[:, None]
    at = first[:, None] + np.round(span * np.array(SAMPLE_FRACTIONS)[None, :]).astype(np.int64)
    before = np.maximum(at - 1, first[:, None])
    after = np.minimum(at + 1, last[:, None])
    points = net.coords[at] / COORD_SCALE
    delta = (net.coords[after].astype(np.int64) - net.coords[before]) / COORD_SCALE
    delta[..., 0] *= np.cos(np.radians(points[..., 1]))
    return points, _unit(delta.reshape(-1, 2)).reshape(delta.shape)


def main_chains(net: Network) -> list[np.ndarray]:
    """Split the network into main-stem chains, each listed from its downstream end upstream.

    Going upstream from a reach, its chain continues into the tributary that
    drains the largest area; every other tributary starts a chain of its own.
    Each reach is in exactly one chain. A river usually keeps its name along a
    chain, though a chain can carry several names in turn (the Platte becomes
    the North Platte).
    """
    count = len(net)
    main_up = np.full(count, -1, dtype=np.int64)
    has_down = np.flatnonzero(net.downstream >= 0)
    # Visit tributaries smallest first, so the largest is the one left in place.
    for index in has_down[np.lexsort((net.order[has_down], net.area_km2[has_down]))].tolist():
        main_up[net.downstream[index]] = index
    is_main = np.zeros(count, dtype=bool)
    is_main[main_up[main_up >= 0]] = True
    chains = []
    for bottom in np.flatnonzero(~is_main).tolist():
        chain = [bottom]
        while main_up[chain[-1]] >= 0:
            chain.append(int(main_up[chain[-1]]))
        chains.append(np.array(chain, dtype=np.int64))
    return chains


def _runs(values: np.ndarray) -> list[tuple[int, int]]:
    """(start, end) of each stretch of equal values."""
    edges = np.flatnonzero(values[1:] != values[:-1]) + 1
    bounds = [0, *edges.tolist(), len(values)]
    return list(zip(bounds, bounds[1:]))


def vote_names(net: Network, lines: NamedLines, tolerance_km: float = 3.0, min_votes: int = 3) -> np.ndarray:
    """Each reach's name by majority of its sample points, before any use of the network."""
    points, _ = reach_samples(net)
    km, nearest = nearest_line_point(lines, points.reshape(-1, 2))
    votes = np.where(km <= tolerance_km, lines.name_index[np.maximum(nearest, 0)], NO_NAME).reshape(points.shape[:2])
    ordered = np.sort(votes, axis=1)
    middle = ordered[:, votes.shape[1] // 2]  # with a majority of 3 of 5, the winner is the median
    agree = (votes == middle[:, None]).sum(axis=1)
    return np.where((middle != NO_NAME) & (agree >= min_votes), middle, NO_NAME).astype(np.int32)


def smooth_along_chains(
    net: Network,
    names: np.ndarray,
    chains: list[np.ndarray] | None = None,
    min_run_km: float = 10.0,
    max_gap_km: float = 40.0,
    bleed_km: float = 30.0,
) -> np.ndarray:
    """Make names consistent along each main-stem chain.

    Votes go wrong where two named lines meet (the tributary's line is the
    nearest for a reach or two of the main river) and where a small stream runs
    beside a named river. Three repairs, in this order:

    1. A stretch between two stretches of one name takes that name, if it is
       named and shorter than `min_run_km`, or unnamed and shorter than
       `max_gap_km`. This is done again after repair 2.
    2. Any other named stretch shorter than `min_run_km` takes the name of the
       stretch next to it in the chain if there is one, and otherwise loses its
       name. An unnamed stretch shorter than `max_gap_km` at the very end of
       the network takes the name above it: a river keeps its name to its mouth.
    3. A stretch shorter than `bleed_km` at the downstream end of a chain loses
       its name if the river the chain joins has that name on both sides of
       the junction: the name belongs to that river, not to this stream.
    4. An unnamed stretch shorter than `max_gap_km` at the downstream end of a
       chain takes the name above it if the river the chain joins has that
       name too: the same river, carried on below a larger tributary.
    5. A stretch shorter than `bleed_km` at the downstream end of a chain, with
       another name, takes the name of the river the chain joins if the chain
       has that name above the stretch: again the same river on both sides.
    """
    names = names.copy()
    chains = main_chains(net) if chains is None else chains
    length_km = net.length_m / 1000.0
    for chain in chains:
        values = names[chain]
        if (values == NO_NAME).all():
            continue
        km = length_km[chain]

        def fill_between() -> None:
            runs = _runs(values)
            for position, (start, end) in enumerate(runs):
                if position == 0 or position == len(runs) - 1:
                    continue
                before, after = values[runs[position - 1][0]], values[runs[position + 1][0]]
                limit = max_gap_km if values[start] == NO_NAME else min_run_km
                if before == after and before != NO_NAME and km[start:end].sum() < limit:
                    values[start:end] = before

        fill_between()
        runs = _runs(values)
        long_enough = [values[a] != NO_NAME and km[a:b].sum() >= min_run_km for a, b in runs]
        settled = values.copy()
        for position, (start, end) in enumerate(runs):
            if values[start] == NO_NAME or long_enough[position]:
                continue
            beside = [p for p in (position - 1, position + 1) if 0 <= p < len(runs) and long_enough[p]]
            settled[start:end] = values[runs[beside[0]][0]] if beside else NO_NAME
        values = settled
        fill_between()  # a gap may now lie between two stretches of one name
        runs = _runs(values)
        if len(runs) > 1 and values[0] == NO_NAME and net.downstream[chain[0]] < 0 and km[: runs[0][1]].sum() < max_gap_km:
            values[: runs[0][1]] = values[runs[1][0]]
        names[chain] = values
    # Bleed can only be judged once the larger river's own names are settled.
    main_up = np.full(len(net), -1, dtype=np.int64)
    for chain in chains:
        main_up[chain[:-1]] = chain[1:]
    for chain in chains:
        joined = int(net.downstream[chain[0]])
        if joined < 0:
            continue
        runs = _runs(names[chain])
        start, end = runs[0]
        if names[chain[0]] == NO_NAME:
            if len(runs) > 1 and names[chain[end]] == names[joined] and length_km[chain[start:end]].sum() < max_gap_km:
                names[chain[start:end]] = names[joined]
            continue
        if names[joined] not in (NO_NAME, names[chain[0]]) and length_km[chain[start:end]].sum() < bleed_km:
            above = 1
            if len(runs) > 2 and names[chain[runs[1][0]]] == NO_NAME and length_km[chain[runs[1][0] : runs[1][1]]].sum() < max_gap_km:
                above = 2
            if len(runs) > above and names[chain[runs[above][0]]] == names[joined]:
                names[chain[: runs[above][0]]] = names[joined]
                continue
        sibling = int(main_up[joined])
        if (
            names[joined] == names[chain[0]]
            and sibling >= 0
            and names[sibling] == names[chain[0]]
            and length_km[chain[start:end]].sum() < bleed_km
        ):
            names[chain[start:end]] = NO_NAME
    return names


def match_lines(net: Network, lines: NamedLines, tolerance_km: float = 3.0) -> np.ndarray:
    """Index into `lines.names` for every reach that runs along a named line, else NO_NAME."""
    return smooth_along_chains(net, vote_names(net, lines, tolerance_km))


def coverage_by_order(net: Network, named: np.ndarray) -> list[tuple[int, int, float, float]]:
    """(stream order, reaches, share of reaches named, share of channel length named) per order."""
    rows = []
    for order in sorted(set(net.order.tolist())):
        mask = net.order == order
        length = net.length_m[mask].astype(np.float64)
        rows.append((order, int(mask.sum()), float(named[mask].mean()), float(length[named[mask]].sum() / length.sum())))
    return rows


# --- Named points: a gazetteer's stream entries, each placed at the stream's mouth. ---

SOURCE_NONE, SOURCE_LINE, SOURCE_LINE_AND_POINT, SOURCE_POINT = 0, 1, 2, 3

# Words that say what a feature is rather than which one. "Platte River" is the
# line named "Platte"; "North Platte River" is not.
GENERIC_WORDS = frozenset(
    "river creek stream brook fork branch run rio río riviere rivière fleuve arroyo wash canal the de del la le el of".split()
)
_OPPOSITES = {"north": ("south", 1, 1), "south": ("north", 1, -1), "east": ("west", 0, 1), "west": ("east", 0, -1)}


@dataclass
class ReachNames:
    names: list[str]
    index: np.ndarray  # int32 per reach into `names`, or NO_NAME
    source: np.ndarray  # uint8 per reach: one of the SOURCE_ values


_ABBREVIATIONS = {"st": "saint", "fk": "fork", "n": "north", "s": "south", "e": "east", "w": "west", "mt": "mount", "ft": "fort"}


def _words(name: str) -> list[str]:
    words = "".join(c if c.isalnum() else " " for c in name.lower()).split()
    return [_ABBREVIATIONS.get(word, word) for word in words]


def river_key(name: str) -> str:
    """What is left of a name without generic words, spacing or punctuation: "St. Croix River" -> "saintcroix"."""
    return "".join(word for word in _words(name) if word not in GENERIC_WORDS)


def same_river(line_name: str, point_name: str) -> bool:
    """True if two names differ only by generic words, spacing, punctuation or common abbreviations."""
    key = river_key(line_name)
    return key != "" and key == river_key(point_name)


def _by_compass(net: Network, reaches: list[int], point_names: list[str]) -> list[int] | None:
    """Pair two names like "North Fork" and "South Fork" with two tributaries by where each comes from.

    Returns the reach for each name, or None when the names do not differ by
    opposite compass words or the tributaries do not clearly lie that way.
    """
    first, second = (set(_words(name)) for name in point_names)
    for word, (opposite, axis, sign) in _OPPOSITES.items():
        if word in first and opposite in second and opposite not in first and word not in second:
            starts = [net.coords[net.offsets[reach], axis] / COORD_SCALE for reach in reaches]
            if abs(starts[0] - starts[1]) * KM_PER_DEGREE < 0.5:
                return None
            ahead = 0 if (starts[0] - starts[1]) * sign > 0 else 1
            return [reaches[ahead], reaches[1 - ahead]]
    return None


def match_points(
    net: Network,
    line_names: np.ndarray,
    lines: NamedLines,
    point_lonlat: np.ndarray,
    point_names: list[str],
    tolerance_km: float = 0.3,
    chains: list[np.ndarray] | None = None,
    confirm_km: float = 10.0,
    minor_share: float = 0.4,
) -> tuple[ReachNames, dict[str, int]]:
    """Add gazetteer names to reaches already matched against named lines.

    A stream's point is at its mouth, so it is looked for at the downstream end
    of a reach: at a junction, or at the end of the network. There the name
    goes to the tributary it can only belong to:

    - A point that repeats the line name of a river meeting there belongs to
      that river and is not offered to the others.
    - One other point and one unnamed tributary: the name is that tributary's.
      With the main river unnamed as well, it goes to the smaller stream, since
      a river keeps its name past a tributary's mouth.
    - Two points and two unnamed tributaries are paired only by compass words
      (North Fork from the north). Anything else is left unnamed, and no name
      is carried upstream through that junction.

    A name then runs up the stream's main stem until it meets a reach that has
    a name of its own. It also stops below a junction where another unnamed
    tributary drains more than `minor_share` of the main one's area: with no
    point there, either branch could be the one that carries the name on.

    Separately, a stretch with a line name takes its full name ("Missouri"
    becomes "Missouri River") from a point of the same river within
    `confirm_km` of its downstream end. A large river's mouth is a wide place,
    and matching names make the looser distance safe.

    Returns the names and counts of what happened.
    """
    chains = main_chains(net) if chains is None else chains
    count = len(net)
    main_up = np.full(count, -1, dtype=np.int64)
    for chain in chains:
        main_up[chain[:-1]] = chain[1:]
    by_downstream = np.argsort(net.downstream, kind="stable")
    sorted_downstream = net.downstream[by_downstream]

    def upstream_of(reach: int) -> list[int]:
        low, high = np.searchsorted(sorted_downstream, reach, side="left"), np.searchsorted(sorted_downstream, reach, side="right")
        return by_downstream[low:high].tolist()

    names = list(lines.names)
    lookup: dict[str, int] = {}

    def name_id(name: str) -> int:
        if name not in lookup:
            lookup[name] = len(names)
            names.append(name)
        return lookup[name]

    index = line_names.astype(np.int32).copy()
    source = np.where(index != NO_NAME, SOURCE_LINE, SOURCE_NONE).astype(np.uint8)
    stats = dict(points=len(point_names), at_a_reach_end=0, confirmed_line=0, named_stream=0, by_compass=0, ambiguous=0, stopped_at_even_fork=0)

    ends = net.coords[net.offsets[1:] - 1] / COORD_SCALE
    end_index = NamedLines(["end"], ends, np.zeros_like(ends), np.zeros(count, dtype=np.int32))
    km, nearest = nearest_line_point(end_index, point_lonlat)
    at_node: dict[int, list[int]] = {}  # junction (the reach below it, or -1 - reach at a network end) -> points
    for point in np.flatnonzero(km <= tolerance_km).tolist():
        reach = int(nearest[point])
        below = int(net.downstream[reach])
        at_node.setdefault(below if below >= 0 else -1 - reach, []).append(point)
        stats["at_a_reach_end"] += 1

    starts: list[tuple[int, int]] = []  # (reach, name id): a stream named from its mouth
    blocked = np.zeros(count, dtype=bool)  # reaches with an unresolved junction at their upstream end
    for node, points in at_node.items():
        tributaries = upstream_of(node) if node >= 0 else [-1 - node]
        if node >= 0 and len(tributaries) < 2:
            continue  # not a junction: more likely the mouth of a stream too small to be in the network
        left = []
        taken: set[int] = set()
        for point in points:
            match = [t for t in tributaries if t not in taken and index[t] != NO_NAME and same_river(names[index[t]], point_names[point])]
            if match:
                taken.add(match[0])
            elif node >= 0 and index[node] != NO_NAME and same_river(names[index[node]], point_names[point]):
                continue  # the river below the junction, listed again here
            else:
                left.append(point)
        left = sorted(set(left), key=lambda p: point_names[p])
        distinct = sorted({point_names[p] for p in left})
        free = sorted((t for t in tributaries if index[t] == NO_NAME), key=lambda t: (net.area_km2[t], net.order[t]))
        if not distinct or not free:
            continue
        if len(distinct) == 1 and len(free) <= 2:
            starts.append((free[0], name_id(distinct[0])))
            stats["named_stream"] += 1
            continue
        paired = _by_compass(net, free, distinct) if len(distinct) == 2 and len(free) == 2 else None
        if paired:
            starts.extend((reach, name_id(name)) for reach, name in zip(paired, distinct))
            stats["by_compass"] += 2
        else:
            stats["ambiguous"] += len(distinct)
            if node >= 0:
                blocked[node] = True

    # A line name's full name: the nearest point of the same river near the stretch's downstream end.
    by_key: dict[str, list[int]] = {}
    for point, name in enumerate(point_names):
        by_key.setdefault(river_key(name), []).append(point)
    below = net.downstream
    line_bottoms = np.flatnonzero((line_names != NO_NAME) & ((below < 0) | (line_names[np.maximum(below, 0)] != line_names)))
    for reach in line_bottoms.tolist():
        candidates = by_key.get(river_key(lines.names[line_names[reach]]), [])
        if not candidates:
            continue
        where = point_lonlat[candidates]
        dlon = (where[:, 0] - ends[reach, 0]) * np.cos(np.radians(ends[reach, 1]))
        distance = np.hypot(dlon, where[:, 1] - ends[reach, 1]) * KM_PER_DEGREE
        if distance.min() > confirm_km:
            continue
        full = name_id(point_names[candidates[int(np.argmin(distance))]])
        stats["confirmed_line"] += 1
        current = reach
        while current >= 0:
            index[current], source[current] = full, SOURCE_LINE_AND_POINT
            same = [u for u in upstream_of(current) if source[u] == SOURCE_LINE and line_names[u] == line_names[reach]]
            current = max(same, key=lambda u: net.area_km2[u]) if same else -1

    # A stream named from its mouth: up its main stem until another name begins.
    is_start = np.zeros(count, dtype=bool)
    for reach, _ in starts:
        is_start[reach] = True
    for reach, name in starts:
        current = reach
        while current >= 0 and source[current] == SOURCE_NONE:
            index[current], source[current] = name, SOURCE_POINT
            if blocked[current]:
                break
            above = upstream_of(current)
            current = int(main_up[current])
            if current < 0 or is_start[current]:
                break
            rivals = [u for u in above if u != current and source[u] == SOURCE_NONE and not is_start[u]]
            if any(net.area_km2[u] > minor_share * net.area_km2[current] for u in rivals):
                stats["stopped_at_even_fork"] += 1
                break
    return ReachNames(names, index, source), stats


def natural_earth_lines(zip_paths: list[str]) -> NamedLines:
    """Named river and lake centrelines from Natural Earth shapefile archives."""
    from . import shapefile

    lines = []
    for path in zip_paths:
        for feature in shapefile.read_zip(path):
            if feature.attributes.get("name"):
                lines.extend((feature.attributes["name"], part) for part in feature.parts)
    return build_lines(lines)


def name_reaches(net: Network, lines: NamedLines, stream_lonlat: np.ndarray, stream_names: list[str]) -> tuple[ReachNames, dict[str, int]]:
    """Name a region's reaches from named lines first, then gazetteer stream points."""
    chains = main_chains(net)
    line_names = smooth_along_chains(net, vote_names(net, lines), chains)
    return match_points(net, line_names, lines, stream_lonlat, stream_names, chains=chains)


# Words that already say a name is a watercourse; a bare name without one gets "River".
WATER_WORDS = GENERIC_WORDS - frozenset("the de del la le el of".split()) | frozenset(
    "bayou slough wadi oued nahr draw gulch prong kill".split()
)


def full_line_names(zip_paths: list[str]) -> dict[str, str]:
    """Full names for line names, where an archive has them: "Platte" -> "Platte River".

    Only the North America archive has a `name_full` column. A full name is
    used when it is the same river by `same_river`; the most common one wins
    ("Colorado" is "Colorado River" far more often than "Rio Colorado").
    """
    from collections import Counter

    from . import shapefile

    seen: dict[str, Counter] = {}
    for path in zip_paths:
        for feature in shapefile.read_zip(path):
            name, full = feature.attributes.get("name"), feature.attributes.get("name_full")
            if name and full and full != name and same_river(name, full):
                seen.setdefault(name, Counter())[full] += 1
    return {name: counts.most_common(1)[0][0] for name, counts in seen.items()}


def display_name(line_name: str, full_names: dict[str, str]) -> str:
    """A line's name as shown to a person: its full name if known, else with "River" added when no word says what it is."""
    if line_name in full_names:
        return full_names[line_name]
    if any(word in WATER_WORDS for word in _words(line_name)):
        return line_name
    return line_name + " River"


def labels(
    river: ReachNames, full_names: dict[str, str], in_lake: np.ndarray | None = None,
    lake_names: list[str] | None = None, lake_index: np.ndarray | None = None,
) -> tuple[list[str], np.ndarray]:
    """The name stored with each reach: (names, index per reach or NO_NAME).

    A name that came from a line alone is shown by `display_name`. A reach in
    a lake carries the lake's name, or none: the river's name does not apply
    to the open water.
    """
    names: list[str] = []
    position: dict[str, int] = {}

    def place(name: str) -> int:
        if name not in position:
            position[name] = len(names)
            names.append(name)
        return position[name]

    shown = [place(display_name(name, full_names)) for name in river.names]
    plain = [place(name) for name in river.names]
    index = np.full(len(river.index), NO_NAME, dtype=np.int32)
    named = river.index != NO_NAME
    from_line = named & (river.source == SOURCE_LINE)
    index[from_line] = np.array(shown, dtype=np.int32)[river.index[from_line]]
    index[named & ~from_line] = np.array(plain, dtype=np.int32)[river.index[named & ~from_line]]
    if in_lake is not None:
        index[in_lake] = NO_NAME
        if lake_names is not None and lake_index is not None:
            lake_position = np.array([place(name) for name in lake_names] + [NO_NAME], dtype=np.int32)
            index[in_lake] = lake_position[lake_index[in_lake]]
    return names, index
