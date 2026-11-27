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
