import numpy as np
import pytest

from raindrop_pipeline.network import COORD_SCALE, NO_LINK, Network


def tiny_network() -> Network:
    """Three reaches in a row plus one tributary joining the middle one.

        0 --> 1 --> 2 --> (leaves region, link 99)
        3 ----^
    """
    lines = [
        [(-100.0, 40.0), (-99.5, 40.0)],
        [(-99.5, 40.0), (-99.0, 40.0)],
        [(-99.0, 40.0), (-98.0, 40.0)],
        [(-99.5, 41.0), (-99.5, 40.0)],
    ]
    coords = np.round(np.array([p for line in lines for p in line]) * COORD_SCALE).astype(np.int32)
    return Network(
        linkno=np.array([10, 11, 12, 13]),
        downstream=np.array([1, 2, NO_LINK, 1]),
        downstream_linkno=np.array([11, 12, 99, 11]),
        order=np.array([1, 2, 2, 1], dtype=np.int16),
        length_m=np.array([1000, 2000, 3000, 4000], dtype=np.float32),
        area_km2=np.array([10, 30, 40, 15], dtype=np.float32),
        offsets=np.array([0, 2, 4, 6, 8]),
        coords=coords,
    )


def test_trace_follows_downstream_links():
    net = tiny_network()
    assert net.trace(0) == [0, 1, 2]
    assert net.trace(3) == [3, 1, 2]
    assert net.trace(2) == [2]


def test_trace_detects_cycles():
    net = tiny_network()
    net.downstream[2] = 0
    with pytest.raises(ValueError):
        net.trace(0)


def test_path_length():
    net = tiny_network()
    assert net.path_length_km(net.trace(3)) == pytest.approx(9.0)


def test_leaves_region():
    net = tiny_network()
    assert net.leaves_region(2)
    assert not net.leaves_region(0)
    net.downstream_linkno[2] = -1
    assert not net.leaves_region(2)


def test_nearest_reach():
    net = tiny_network()
    reach, km = net.nearest_reach(-99.5, 40.9)
    assert reach == 3
    assert km == pytest.approx(11.1, abs=0.2)
    assert net.nearest_reach(-98.1, 40.01)[0] == 2


def test_nearest_reach_outside_window():
    with pytest.raises(LookupError):
        tiny_network().nearest_reach(0.0, 0.0)


def test_min_distance_to_path():
    net = tiny_network()
    assert net.min_distance_km(net.trace(0), -98.0, 40.0) == pytest.approx(0.0, abs=1e-6)
    assert net.min_distance_km([3], -98.0, 40.0) > 100
