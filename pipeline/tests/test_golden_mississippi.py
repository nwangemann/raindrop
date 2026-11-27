"""Golden journeys through the Mississippi region (GEOGLOWS VPU 714).

These need the downloaded source file and are skipped without it.
"""

import os

import pytest

from raindrop_pipeline.network import load_cached

SOURCE = os.path.join(os.path.dirname(__file__), "..", "data", "geoglows", "streams_714.gpkg")

pytestmark = pytest.mark.skipif(not os.path.exists(SOURCE), reason="streams_714.gpkg not downloaded")

# Places on the lower Mississippi that every journey from the basin must pass.
VICKSBURG = (-90.90, 32.32)
BATON_ROUGE = (-91.19, 30.44)


@pytest.fixture(scope="module")
def net():
    return load_cached(SOURCE)


def journey(net, lon, lat):
    reach, snap_km = net.nearest_reach(lon, lat)
    assert snap_km < 5, f"nearest reach is {snap_km:.1f} km away"
    return net.trace(reach)


def assert_reaches_gulf(net, path):
    end = net.reach_lonlat(path[-1])[-1]
    assert not net.leaves_region(path[-1])
    assert 28.5 < end[1] < 30.5 and -92.5 < end[0] < -88.5, f"ends at {end}"
    assert net.min_distance_km(path, *VICKSBURG) < 10


# name, (lon, lat), waypoints the path must pass within 10 km of, (min km, max km)
JOURNEYS = [
    (
        "Denver via South Platte, Platte, Missouri",
        (-104.9903, 39.7392),
        # North Platte, the Platte's mouth at Plattsmouth (south of Omaha), Kansas City, St. Louis, Memphis.
        [(-100.76, 41.13), (-95.88, 41.05), (-94.58, 39.10), (-90.19, 38.63), (-90.05, 35.15)],
        (3200, 4600),
    ),
    (
        "Minneapolis down the Mississippi",
        (-93.265, 44.978),
        [(-91.25, 43.80), (-90.19, 38.63), (-90.05, 35.15)],
        (2400, 3400),
    ),
    (
        "Pittsburgh down the Ohio",
        (-80.01, 40.44),
        [(-84.51, 39.10), (-85.76, 38.26), (-89.13, 37.00), (-90.05, 35.15)],
        (2700, 3800),
    ),
    (
        "Billings via Yellowstone and Missouri",
        (-108.50, 45.78),
        [(-100.78, 46.81), (-95.93, 41.26), (-90.19, 38.63)],
        (4000, 6000),
    ),
    (
        "Tulsa via Arkansas",
        (-95.99, 36.15),
        [(-92.29, 34.75)],
        (1300, 2200),
    ),
]


@pytest.mark.parametrize("name,start,waypoints,length_range", JOURNEYS, ids=[j[0] for j in JOURNEYS])
def test_journey(net, name, start, waypoints, length_range):
    path = journey(net, *start)
    assert_reaches_gulf(net, path)
    for lon, lat in waypoints:
        assert net.min_distance_km(path, lon, lat) < 10, f"misses waypoint ({lon}, {lat})"
    km = net.path_length_km(path)
    assert length_range[0] < km < length_range[1], f"length {km:.0f} km"


def test_order_never_decreases_downstream(net):
    path = journey(net, -104.9903, 39.7392)
    orders = net.order[path]
    assert (orders[1:] >= orders[:-1]).all()


def test_no_cycles_and_every_reach_terminates(net):
    # Each reach's downstream index is either another reach or the end.
    assert ((net.downstream >= -1) & (net.downstream < len(net))).all()
    # Spot-check a spread of reaches; trace() raises on a cycle.
    for index in range(0, len(net), max(1, len(net) // 2000)):
        net.trace(index)


# --- The same journeys using only the published tile and trunk files. ---

OUT = os.path.join(os.path.dirname(__file__), "..", "out")
needs_tiles = pytest.mark.skipif(
    not os.path.exists(os.path.join(OUT, "trunk", "714.bin")),
    reason="tiles not built (python build_region.py data/geoglows/streams_714.gpkg 714 out)",
)


@needs_tiles
@pytest.mark.parametrize("name,start,waypoints,length_range", JOURNEYS, ids=[j[0] for j in JOURNEYS])
def test_tile_journey_matches_source_network(net, name, start, waypoints, length_range):
    from raindrop_pipeline.tiles import TileTracer

    tracer = TileTracer(OUT)
    reach_id, snap_km, tile, _ = tracer.snap(*start)
    assert snap_km < 5
    path = tracer.trace(reach_id, tile)

    # Identical chain of reaches to tracing the source network from the same reach.
    source_index = int((net.linkno == reach_id).nonzero()[0][0])
    expected = [int(net.linkno[i]) for i in net.trace(source_index)]
    assert [step[0] for step in path] == expected
    assert length_range[0] < sum(step[2] for step in path) / 1000 < length_range[1]

    # Geometry is continuous and ends in the Gulf.
    for (_, _, _, a), (_, _, _, b) in zip(path, path[1:]):
        assert abs(a[-1] - b[0]).max() <= 1
    end = path[-1][3][-1] * 1e-5
    assert 28.5 < end[1] < 30.5 and -92.5 < end[0] < -88.5

    # A journey should need few files: tiles until the trunk takes over.
    tile_fetches = [f for f in tracer.fetched if f.startswith("tiles")]
    assert tracer.fetched.count("trunk/714.bin") == 1
    assert len(tile_fetches) <= 4, tracer.fetched


@needs_tiles
def test_tile_snap_agrees_with_source_network(net):
    from raindrop_pipeline.tiles import TileTracer

    tracer = TileTracer(OUT)
    rng = __import__("numpy").random.default_rng(7)
    agree = total = 0
    for _ in range(200):
        lon, lat = rng.uniform(-104, -84), rng.uniform(33, 46)
        try:
            source_reach, source_km = net.nearest_reach(lon, lat, search_deg=0.3)
        except LookupError:
            continue
        reach_id, km, _, _ = tracer.snap(lon, lat)
        total += 1
        # Simplified geometry may move a line by up to the 60 m tolerance.
        assert km <= source_km + 0.1
        agree += int(net.linkno[source_reach]) == reach_id
    assert total > 150
    assert agree / total > 0.9
