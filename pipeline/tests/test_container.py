import numpy as np
import pytest

from raindrop_pipeline import container
from raindrop_pipeline.container import KIND_TILE, KIND_TRUNK, NO_DOWNSTREAM, Reaches


def sample(kind=KIND_TILE) -> Reaches:
    return Reaches(
        kind=kind,
        regions=[714],
        origin=(-10500000, 3900000),
        # Deliberately unsorted: the writer must sort by id.
        ids=np.array([760000300, 760000100, 760000200]),
        downstream=np.array([NO_DOWNSTREAM, 760000200, 760000300]),
        orders=np.array([4, 2, 3], dtype=np.uint8),
        lengths_m=np.array([5000, 1200, 800]),
        lines=[
            np.array([[-10490000, 3970000], [-10480000, 3975000]]),
            np.array([[-10499030, 3973920], [-10495000, 3972000], [-10492000, 3971000]]),
            np.array([[-10492000, 3971000], [-10490000, 3970000]]),
        ],
    )


def test_round_trip_sorts_by_id():
    back = container.read(container.write(sample()))
    assert back.kind == KIND_TILE and back.regions == [714] and back.origin == (-10500000, 3900000)
    assert back.ids.tolist() == [760000100, 760000200, 760000300]
    assert back.downstream.tolist() == [760000200, 760000300, NO_DOWNSTREAM]
    assert back.orders.tolist() == [2, 3, 4]
    assert back.lengths_m.tolist() == [1200, 800, 5000]
    assert back.lines[0].tolist() == [[-10499030, 3973920], [-10495000, 3972000], [-10492000, 3971000]]
    assert back.lines[2].tolist() == [[-10490000, 3970000], [-10480000, 3975000]]


def test_downstream_with_smaller_id_round_trips():
    reaches = sample()
    reaches.downstream = np.array([760000100, NO_DOWNSTREAM, 5])
    back = container.read(container.write(reaches))
    assert back.downstream.tolist() == [NO_DOWNSTREAM, 5, 760000100]


def test_index_of():
    back = container.read(container.write(sample(KIND_TRUNK)))
    assert back.kind == KIND_TRUNK
    assert back.index_of(760000200) == 1
    assert back.index_of(760000250) == -1
    assert back.index_of(999999999999) == -1


def test_empty_file_round_trips():
    empty = Reaches(KIND_TILE, [], (0, 0), np.array([], dtype=np.int64), np.array([], dtype=np.int64),
                    np.array([], dtype=np.uint8), np.array([], dtype=np.int64), [])
    back = container.read(container.write(empty))
    assert len(back.ids) == 0 and back.lines == []


def test_rejects_bad_input():
    data = container.write(sample())
    with pytest.raises(ValueError):
        container.read(b"NOPE" + data[4:])
    with pytest.raises(ValueError):
        container.read(data[:4] + bytes([99]) + data[5:])
    with pytest.raises(ValueError):
        container.read(data + b"\0")
    duplicate = sample()
    duplicate.ids = np.array([1, 1, 2])
    with pytest.raises(ValueError):
        container.write(duplicate)


def test_branches_follow_their_reach_through_sorting():
    reaches = sample()
    # Position 1 before sorting is reach 760000100, which sorts to position 0.
    reaches.branches = [(1, np.array([[-10499900, 3974500], [-10499030, 3973920]]))]
    back = container.read(container.write(reaches))
    assert len(back.branches) == 1
    parent, line = back.branches[0]
    assert back.ids[parent] == 760000100
    assert line.tolist() == [[-10499900, 3974500], [-10499030, 3973920]]
    assert line[-1].tolist() == back.lines[parent][0].tolist()


def other_region() -> Reaches:
    """Two reaches of region 703 in the same tile as `sample`, one with a branch."""
    return Reaches(
        kind=KIND_TILE,
        regions=[703],
        origin=(-10500000, 3900000),
        ids=np.array([730000050, 760000150]),
        downstream=np.array([NO_DOWNSTREAM, 730000050]),
        orders=np.array([3, 2], dtype=np.uint8),
        lengths_m=np.array([900, 700]),
        lines=[
            np.array([[-10410000, 3910000], [-10420000, 3905000]]),
            np.array([[-10400000, 3915000], [-10410000, 3910000]]),
        ],
        branches=[(1, np.array([[-10399000, 3916000], [-10400000, 3915000]]))],
    )


def test_merged_file_records_each_reach_region():
    first = sample()
    first.branches = [(1, np.array([[-10499900, 3974500], [-10499030, 3973920]]))]
    back = container.read(container.write(container.merge(first, other_region())))
    assert back.regions == [714, 703]
    assert back.ids.tolist() == [730000050, 760000100, 760000150, 760000200, 760000300]
    assert [back.region_of(p) for p in range(5)] == [703, 714, 703, 714, 714]
    assert back.downstream.tolist() == [NO_DOWNSTREAM, 760000200, 730000050, 760000300, NO_DOWNSTREAM]
    # Each branch still ends where its own reach begins.
    assert sorted(int(back.ids[p]) for p, _ in back.branches) == [760000100, 760000150]
    for parent, line in back.branches:
        assert line[-1].tolist() == back.lines[parent][0].tolist()


def test_single_region_file_has_no_region_index():
    one = container.write(sample())
    declared = sample()
    declared.regions = [714, 703]
    two = container.write(declared)
    # A second region costs its header entry (2 bytes) and one index byte per reach.
    assert len(two) == len(one) + 2 + 3
    assert container.read(one).region_index.tolist() == [0, 0, 0]
    assert container.read(two).region_index.tolist() == [0, 0, 0]


def test_select_drops_a_region_and_its_branches():
    merged = container.read(container.write(container.merge(sample(), other_region())))
    keep = np.array(merged.regions)[merged.region_index] != 703
    left = container.select(merged, keep)
    assert left.regions == [714] and left.ids.tolist() == [760000100, 760000200, 760000300]
    assert left.branches == [] and left.region_index.tolist() == [0, 0, 0]
    assert container.write(left) == container.write(sample())
    only = container.select(merged, ~keep)
    assert only.regions == [703] and len(only.branches) == 1
    assert container.write(only) == container.write(other_region())


def test_merge_rejects_mismatched_files_and_shared_ids():
    moved = other_region()
    moved.origin = (0, 0)
    with pytest.raises(ValueError):
        container.merge(sample(), moved)
    with pytest.raises(ValueError):
        container.merge(sample(), sample(KIND_TRUNK))
    with pytest.raises(ValueError):
        container.write(container.merge(sample(), sample()))


def test_rejects_region_index_out_of_range():
    data = bytearray(container.write(container.merge(sample(), other_region())))
    # Header: magic 4, version, kind, region count, 2 regions (4), origin (8), count (1),
    # then ids and links; the region index follows the 5 order bytes.
    back = container.read(bytes(data))
    orders = bytes(back.orders.tolist())
    at = bytes(data).index(orders, 20) + len(orders)
    data[at] = 2
    with pytest.raises(ValueError):
        container.read(bytes(data))


def test_lake_and_ending_flags_round_trip_with_the_order():
    reaches = sample()
    # Given in the unsorted order of `sample`: ids 300, 100, 200.
    reaches.in_lake = np.array([True, False, True])
    reaches.ending = np.array([1, 0, 0], dtype=np.uint8)
    plain = container.write(sample())
    data = container.write(reaches)
    assert len(data) == len(plain) + 1  # the flags use spare bits of the order byte; one byte for the ending's name
    back = container.read(data)
    assert back.orders.tolist() == [2, 3, 4]
    assert back.in_lake.tolist() == [False, True, True]
    assert back.ending.tolist() == [0, 0, 1]
    assert container.read(plain).in_lake.tolist() == [False] * 3


def test_flags_survive_select_and_merge():
    first = sample()
    first.in_lake = np.array([True, False, False])
    second = other_region()
    second.ending = np.array([3, 0], dtype=np.uint8)
    merged = container.read(container.write(container.merge(first, second)))
    by_id = {int(i): (bool(l), int(e)) for i, l, e in zip(merged.ids, merged.in_lake, merged.ending)}
    assert by_id[760000300] == (True, 0) and by_id[730000050] == (False, 3) and by_id[760000150] == (False, 0)
    kept = container.select(merged, merged.ending == 3)
    assert kept.ids.tolist() == [730000050] and kept.ending.tolist() == [3]


def test_rejects_order_or_ending_too_large_for_its_bits():
    big = sample()
    big.orders = np.array([16, 2, 3], dtype=np.uint8)
    with pytest.raises(ValueError):
        container.write(big)
    bad = sample()
    bad.ending = np.array([4, 0, 0], dtype=np.uint8)
    with pytest.raises(ValueError):
        container.write(bad)


def named_sample() -> Reaches:
    reaches = sample()  # ids 300, 100, 200 before sorting
    reaches.names = ["Río Niño", "Never Used", "Lake Long"]
    reaches.name_index = np.array([2, container.NO_NAME, 0], dtype=np.int32)
    reaches.in_lake = np.array([True, False, False])
    reaches.reservoir = np.array([True, False, True])  # the last is not in a lake: not stored
    return reaches


def test_names_round_trip_and_unused_names_are_dropped():
    data = container.write(named_sample())
    back = container.read(data)
    assert back.names == ["Lake Long", "Río Niño"]
    assert [back.name_of(i) for i in range(3)] == [None, "Río Niño", "Lake Long"]
    assert back.reservoir.tolist() == [False, False, True]
    assert b"Never Used" not in data and "Río Niño".encode() in data
    # A file without names costs one byte for the table and one per reach.
    assert len(container.write(sample())) == len(data) - len("Lake Long") - len("Río Niño".encode()) - 2


def test_names_survive_select_and_merge():
    merged = container.read(container.write(container.merge(named_sample(), other_region())))
    assert {merged.name_of(i) for i in range(len(merged.ids))} >= {"Río Niño", "Lake Long", None}
    kept = container.select(merged, np.array(merged.regions)[merged.region_index] == 714)
    assert [kept.name_of(i) for i in range(3)] == [None, "Río Niño", "Lake Long"]
    assert kept.names == ["Lake Long", "Río Niño"] and kept.reservoir.tolist() == [False, False, True]
    only_one = container.select(kept, kept.ids == 760000200)
    assert only_one.names == ["Río Niño"] and only_one.name_of(0) == "Río Niño"


def test_rejects_name_index_out_of_range():
    data = bytearray(container.write(named_sample()))
    table = bytes(data).index("Río Niño".encode())
    data[table + len("Río Niño".encode()) + 2] = 9  # third reach's name index
    with pytest.raises(ValueError):
        container.read(bytes(data))


def test_ending_names_round_trip_only_on_reaches_that_end_a_network():
    reaches = named_sample()  # ids 300, 100, 200 before sorting
    reaches.names = reaches.names + ["Gulf of Mexico", "Only Here"]
    reaches.ending = np.array([2, 0, 0], dtype=np.uint8)
    reaches.ending_name_index = np.array([3, 4, container.NO_NAME], dtype=np.int32)  # the second ends nothing
    data = container.write(reaches)
    back = container.read(data)
    assert [back.ending_name_of(i) for i in range(3)] == [None, None, "Gulf of Mexico"]
    assert back.names == ["Gulf of Mexico", "Lake Long", "Río Niño"] and b"Only Here" not in data
    assert [back.name_of(i) for i in range(3)] == [None, "Río Niño", "Lake Long"]
    merged = container.read(container.write(container.merge(other_region(), reaches)))
    kept = container.select(merged, np.array(merged.regions)[merged.region_index] == 714)
    assert [kept.ending_name_of(i) for i in range(3)] == [None, None, "Gulf of Mexico"]
    # An ending without a name costs one byte and reads back as none.
    reaches.ending_name_index = None
    reaches.__post_init__()
    assert container.read(container.write(reaches)).ending_name_of(2) is None
