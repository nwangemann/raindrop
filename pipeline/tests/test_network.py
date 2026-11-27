import numpy as np
import pytest

from raindrop_pipeline.network import COORD_SCALE, NO_LINK, Network, split_parts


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
        branch_parent=np.array([], dtype=np.int64),
        branch_offsets=np.array([0]),
        branch_coords=np.empty((0, 2), dtype=np.int32),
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


def test_split_parts_single_part_is_reversed():
    main, branches = split_parts([np.array([[2, 0], [1, 0], [0, 0]])])
    assert main.tolist() == [[0, 0], [1, 0], [2, 0]] and branches == []


def test_split_parts_finds_main_channel_and_branches():
    # Source order: downstream to upstream. Two headwaters meet at (5, 5); the
    # main channel runs from there down to (9, 9).
    left = np.array([[5, 5], [3, 6], [1, 7]])
    right = np.array([[5, 5], [6, 3], [7, 1]])
    main_part = np.array([[9, 9], [7, 7], [5, 5]])
    main, branches = split_parts([left, right, main_part])
    assert main.tolist() == [[5, 5], [7, 7], [9, 9]]
    assert sorted(b.tolist() for b in branches) == [[[1, 7], [3, 6], [5, 5]], [[7, 1], [6, 3], [5, 5]]]
    # Every branch ends where the main channel starts.
    assert all(b[-1].tolist() == main[0].tolist() for b in branches)


def test_nearest_reach_counts_branches_as_their_parent():
    net = tiny_network()
    net.branch_parent = np.array([0])
    net.branch_offsets = np.array([0, 2])
    net.branch_coords = np.round(np.array([(-100.5, 40.6), (-100.0, 40.0)]) * COORD_SCALE).astype(np.int32)
    assert net.nearest_reach(-100.5, 40.61)[0] == 0
    assert net.branches_of(0).tolist() == [0] and net.branches_of(1).tolist() == []


def test_split_parts_joins_a_channel_stored_in_two_parts():
    lower = np.array([[9, 9], [7, 7]])
    upper = np.array([[7, 7], [5, 5], [4, 4]])
    main, branches = split_parts([upper, lower])
    assert main.tolist() == [[4, 4], [5, 5], [7, 7], [9, 9]] and branches == []


def test_split_parts_chain_then_fork():
    lower = np.array([[9, 9], [7, 7]])
    upper = np.array([[7, 7], [5, 5]])
    left = np.array([[5, 5], [1, 7]])
    right = np.array([[5, 5], [7, 1]])
    main, branches = split_parts([left, upper, right, lower])
    assert main.tolist() == [[5, 5], [7, 7], [9, 9]]
    assert sorted(b.tolist() for b in branches) == [[[1, 7], [5, 5]], [[7, 1], [5, 5]]]


def test_split_parts_stream_joining_a_branch_reaches_the_main_channel():
    main_part = np.array([[9, 9], [5, 5]])
    left = np.array([[5, 5], [3, 6]])
    right = np.array([[5, 5], [6, 3]])
    left_a = np.array([[3, 6], [1, 6]])
    left_b = np.array([[3, 6], [3, 8]])
    main, branches = split_parts([main_part, left, right, left_a, left_b])
    assert main.tolist() == [[5, 5], [9, 9]]
    assert all(b[-1].tolist() == [5, 5] for b in branches)
    assert [[1, 6], [3, 6], [5, 5]] in [b.tolist() for b in branches]
    assert [[3, 8], [3, 6], [5, 5]] in [b.tolist() for b in branches]
