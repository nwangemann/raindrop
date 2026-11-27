"""Golden journeys through GEOGLOWS region 703: the Colorado River and the Great Basin.

These need the downloaded source file (and, for the tile tests, a build in
`out/`) and are skipped without them.
"""

import os

import pytest

from raindrop_pipeline.network import load_cached

HERE = os.path.dirname(__file__)
SOURCE = os.path.join(HERE, "..", "data", "geoglows", "streams_703.gpkg")
OUT = os.path.join(HERE, "..", "out")

pytestmark = pytest.mark.skipif(not os.path.exists(SOURCE), reason="streams_703.gpkg not downloaded")
needs_tiles = pytest.mark.skipif(
    not os.path.exists(os.path.join(OUT, "trunk", "703.bin")),
    reason="tiles not built (python build_region.py data/geoglows/streams_703.gpkg 703 out)",
)

GREAT_SALT_LAKE = (-112.83, 41.41)
COLORADO_MOUTH = (-114.73, 31.78)  # head of the Gulf of California
SALTON_SEA = (-115.83, 33.34)
BADWATER_BASIN = (-116.90, 36.37)  # Death Valley: an inland sink with no lake

# name, start (lon, lat), where it must end, waypoints within 10 km, (min km, max km)
JOURNEYS = [
    ("Salt Lake City to the Great Salt Lake", (-111.891, 40.7608), GREAT_SALT_LAKE, [], (60, 250)),
    ("Provo via Utah Lake and the Jordan", (-111.6585, 40.2338), GREAT_SALT_LAKE, [(-111.92, 40.60)], (120, 350)),
    ("Logan via the Bear River", (-111.8338, 41.737), GREAT_SALT_LAKE, [], (120, 450)),
    (
        "Grand Junction down the Colorado",
        (-108.5506, 39.0639),
        COLORADO_MOUTH,
        # Moab, Lees Ferry, Hoover Dam, Yuma.
        [(-109.58, 38.60), (-111.59, 36.87), (-114.74, 36.02), (-114.62, 32.72)],
        (1600, 2400),
    ),
    ("Las Vegas via Lake Mead", (-115.1398, 36.1699), COLORADO_MOUTH, [(-114.74, 36.02), (-114.62, 32.72)], (600, 1000)),
    ("Phoenix via the Salt and Gila", (-112.074, 33.4484), COLORADO_MOUTH, [(-114.62, 32.72)], (400, 800)),
    ("Palm Springs to the Salton Sea", (-116.5453, 33.8303), SALTON_SEA, [], (60, 160)),
    ("Furnace Creek to Badwater Basin", (-116.87, 36.46), BADWATER_BASIN, [], (10, 60)),
]
IDS = [j[0] for j in JOURNEYS]


@pytest.fixture(scope="module")
def net():
    return load_cached(SOURCE)


def near(point, target, km=5.0):
    import math

    dlon = (point[0] - target[0]) * math.cos(math.radians(target[1]))
    return math.hypot(dlon, point[1] - target[1]) * 111.195 < km


@pytest.mark.parametrize("name,start,end,waypoints,length_range", JOURNEYS, ids=IDS)
def test_journey(net, name, start, end, waypoints, length_range):
    reach, snap_km = net.nearest_reach(*start)
    assert snap_km < 5
    path = net.trace(reach)
    assert not net.leaves_region(path[-1])
    assert near(net.reach_lonlat(path[-1])[-1], end), f"ends at {net.reach_lonlat(path[-1])[-1]}"
    for lon, lat in waypoints:
        assert net.min_distance_km(path, lon, lat) < 10, f"misses waypoint ({lon}, {lat})"
    assert length_range[0] < net.path_length_km(path) < length_range[1]


def test_region_is_self_contained_and_continuous(net):
    import numpy as np

    assert not (net.downstream_linkno[net.downstream == -1] > 0).any()
    has = np.flatnonzero(net.downstream >= 0)
    first = net.coords[net.offsets[:-1]]
    last = net.coords[net.offsets[1:] - 1]
    assert (last[has] == first[net.downstream[has]]).all()


@needs_tiles
@pytest.mark.parametrize("name,start,end,waypoints,length_range", JOURNEYS, ids=IDS)
def test_tile_journey_matches_source_network(net, name, start, end, waypoints, length_range):
    from raindrop_pipeline.tiles import TileTracer

    tracer = TileTracer(OUT)
    reach_id, snap_km, tile, _ = tracer.snap(*start)
    assert snap_km < 5
    path = tracer.trace(reach_id, tile)
    source_index = int((net.linkno == reach_id).nonzero()[0][0])
    assert [step[0] for step in path] == [int(net.linkno[i]) for i in net.trace(source_index)]
    assert near(path[-1][3][-1] * 1e-5, end)
    for (_, _, _, a), (_, _, _, b) in zip(path, path[1:]):
        assert (a[-1] == b[0]).all()
    assert len([f for f in tracer.fetched if f.startswith("tiles")]) <= 4, tracer.fetched


@needs_tiles
@pytest.mark.parametrize(
    "start,ending,passes_lake",
    [
        ((-111.891, 40.7608), 1, True), ((-108.5506, 39.0639), 2, True), ((-116.87, 36.46), 3, False),
        ((-116.5453, 33.8303), 1, True), ((-104.9903, 39.7392), 2, False),
    ],
    ids=["Salt Lake City", "Grand Junction", "Furnace Creek", "Palm Springs", "Denver"],
)
def test_tiles_carry_lakes_and_endings(start, ending, passes_lake):
    """Endings: 1 inland lake, 2 the sea, 3 a dry basin (0 when the tiles were built without a coastline)."""
    ends_in_lake = ending == 1
    from raindrop_pipeline.tiles import TileTracer

    tracer = TileTracer(OUT)
    reach_id, _, tile, _ = tracer.snap(*start)
    details = []
    tracer.trace(reach_id, tile, details)
    assert details[-1][1] in ((ending, 0) if ending != 1 else (1,))
    assert all(step[1] == 0 and step[4] is None for step in details[:-1])
    sea = {(-108.5506, 39.0639): "Gulf of California", (-104.9903, 39.7392): "Gulf of Mexico"}.get(start)
    assert details[-1][4] in (sea, None) and (sea is None or details[-1][1] == 0 or details[-1][4] == sea)
    assert any(step[0] for step in details) == passes_lake
    assert details[-1][0] == ends_in_lake


@needs_tiles
@pytest.mark.parametrize(
    "start,expected",
    [
        ((-104.9903, 39.7392), ["Cherry Creek", "South Platte River", "Platte River", "Missouri River", "Mississippi River"]),
        (
            (-106.8175, 39.1911),
            [None, "Roaring Fork River", "Colorado River", "Lake Powell", "Lake Mead", "Lake Mohave", "Lake Havasu", None],
        ),
        (
            (-108.50, 45.78),
            [None, "Yellowstone River", "Missouri River", "Lake Sakakawea", "Lake Oahe", "Lake Francis Case",
             "Lewis and Clark Lake", "Mississippi River"],
        ),
        ((-111.891, 40.7608), [None, "Jordan River", "Great Salt Lake"]),
    ],
    ids=["Denver", "Aspen", "Billings", "Salt Lake City"],
)
def test_tiles_carry_names_ready_to_show(start, expected):
    """Skipped in effect when the tiles were built without the name sources: then every name is None."""
    from raindrop_pipeline.tiles import TileTracer

    tracer = TileTracer(OUT)
    reach_id, _, tile, _ = tracer.snap(*start)
    details = []
    tracer.trace(reach_id, tile, details)
    if all(name is None for _, _, name, _, _ in details):
        pytest.skip("tiles built without names")
    met = []
    for in_lake, _, name, reservoir, _ in details:
        assert not reservoir or in_lake
        # Between lakes the river's name comes back, and some lake stretches have no name: keep first meetings only.
        if not met or (name != met[-1] and (name is None or name not in met)):
            met.append(name)
    assert [name for name in met if name is not None] == [name for name in expected if name is not None]
    assert met[0] == expected[0] and met[-1] == expected[-1]
    lake_names = {name for in_lake, _, name, _, _ in details if in_lake and name}
    river_names = {name for in_lake, _, name, _, _ in details if not in_lake and name}
    assert not lake_names & river_names


@needs_tiles
@pytest.mark.skipif(
    not os.path.exists(os.path.join(OUT, "trunk", "714.bin")), reason="region 714 not built into the same folder"
)
def test_continental_divide_tile_sends_each_side_to_its_own_ocean(net):
    """Tile (-107, 39) straddles the divide: Mississippi reaches to the east, Colorado to the west."""
    from raindrop_pipeline import container
    from raindrop_pipeline.tiles import TileTracer, tile_path

    with open(tile_path(OUT, (-107, 39)), "rb") as handle:
        tile = container.read(handle.read())
    assert sorted(tile.regions) == [703, 714]
    ends = {703: COLORADO_MOUTH, 714: (-89.25, 29.09)}  # 714: mouth of the Mississippi
    for region in (703, 714):
        positions = [p for p in range(len(tile.ids)) if tile.region_of(p) == region]
        assert len(positions) > 20
        # A spread of starting reaches, small streams included.
        for position in positions[:: max(1, len(positions) // 8)]:
            tracer = TileTracer(OUT)
            path = tracer.trace(int(tile.ids[position]), tile)
            assert near(path[-1][3][-1] * 1e-5, ends[region]), (region, int(tile.ids[position]))
            trunks = {f for f in tracer.fetched if f.startswith("trunk")}
            assert trunks == {f"trunk/{region}.bin"}
            if region == 703:
                source_index = int((net.linkno == path[0][0]).nonzero()[0][0])
                assert [step[0] for step in path] == [int(net.linkno[i]) for i in net.trace(source_index)]
