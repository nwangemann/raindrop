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
