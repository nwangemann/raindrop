import numpy as np
import pytest

from raindrop_pipeline import tiles
from raindrop_pipeline.network import COORD_SCALE, NO_LINK, Network


def network() -> Network:
    """A small river crossing several one-degree tiles.

    Reaches 10 (order 2) and 11 (order 5) start in tile (-101, 40) and flow east.
    Reaches 12 and 13 (order 6) start in tile (-100, 40) and are trunk reaches;
    13 ends the network. Reach 14 (order 2) is a tributary in tile (-100, 41)
    joining 12.
    """
    lines = {
        10: [(-100.6, 40.5), (-100.3, 40.5)],
        11: [(-100.3, 40.5), (-99.7, 40.5)],
        12: [(-99.7, 40.5), (-99.2, 40.5)],
        13: [(-99.2, 40.5), (-98.5, 40.5)],
        14: [(-99.7, 41.2), (-99.7, 40.5)],
    }
    ids = sorted(lines)
    coords, offsets = [], [0]
    for reach in ids:
        coords.extend(lines[reach])
        offsets.append(len(coords))
    downstream = {10: 11, 11: 12, 12: 13, 13: None, 14: 12}
    return Network(
        linkno=np.array(ids),
        downstream=np.array([ids.index(downstream[r]) if downstream[r] else NO_LINK for r in ids]),
        downstream_linkno=np.array([downstream[r] or -1 for r in ids]),
        order=np.array([2, 5, 6, 6, 2], dtype=np.int16),
        length_m=np.array([25000, 51000, 42000, 59000, 78000], dtype=np.float32),
        area_km2=np.zeros(5, dtype=np.float32),
        offsets=np.array(offsets),
        coords=np.round(np.array(coords) * COORD_SCALE).astype(np.int32),
        branch_parent=np.array([], dtype=np.int64),
        branch_offsets=np.array([0]),
        branch_coords=np.empty((0, 2), dtype=np.int32),
    )


@pytest.fixture
def root(tmp_path):
    stats = tiles.write_region(network(), 714, str(tmp_path))
    # Tiles (-101, 40), (-100, 40), (-100, 41), and (-99, 40), which reach 13 runs into.
    assert stats["tiles"] == 4 and stats["trunk_reaches"] == 2
    return str(tmp_path)


def test_tile_of_handles_negative_coordinates():
    assert tiles.tile_of(-10060000, 4050000) == (-101, 40)
    assert tiles.tile_of(-10000000, 4000000) == (-100, 40)
    assert tiles.tile_of(50000, -50000) == (0, -1)


def test_snap_finds_nearest_reach_by_segment_distance(root):
    tracer = tiles.TileTracer(root)
    # Far from any vertex of reach 10 but 1.1 km from its middle.
    reach, km, _, _ = tracer.snap(-100.45, 40.51)
    assert reach == 10 and km == pytest.approx(1.11, abs=0.05)


def test_snap_checks_neighbour_tile_when_closer(root):
    tracer = tiles.TileTracer(root)
    # In tile (-101, 41), which has no file; the nearest reach is 14 in the tile to the east.
    reach, _, _, _ = tracer.snap(-100.01, 41.1)
    assert reach == 14
    assert "tiles/-100/41.bin" in tracer.fetched


def test_snap_fails_far_from_data(root):
    with pytest.raises(LookupError):
        tiles.TileTracer(root).snap(10.0, 10.0)


def test_trace_crosses_tiles_then_uses_trunk(root):
    tracer = tiles.TileTracer(root)
    reach, _, tile, _ = tracer.snap(-100.5, 40.5)
    path = tracer.trace(reach, tile)
    assert [step[0] for step in path] == [10, 11, 12, 13]
    assert [step[1] for step in path] == [2, 5, 6, 6]
    assert sum(step[2] for step in path) == 177000
    # One tile for the start, then the trunk; the tile to the east is never read.
    assert tracer.fetched == ["tiles/-101/40.bin", "trunk/714.bin"]


def test_trace_from_tributary(root):
    tracer = tiles.TileTracer(root)
    reach, _, tile, _ = tracer.snap(-99.71, 41.0)
    assert [step[0] for step in tracer.trace(reach, tile)] == [14, 12, 13]


def test_trace_geometry_is_continuous(root):
    tracer = tiles.TileTracer(root)
    reach, _, tile, _ = tracer.snap(-100.5, 40.5)
    path = tracer.trace(reach, tile)
    for (_, _, _, a), (_, _, _, b) in zip(path, path[1:]):
        assert a[-1].tolist() == b[0].tolist()


def test_reach_is_in_every_tile_it_touches(root):
    from raindrop_pipeline import container

    def ids(tile):
        with open(tiles.tile_path(root, tile), "rb") as handle:
            return container.read(handle.read()).ids.tolist()

    assert ids((-101, 40)) == [10, 11]
    assert ids((-100, 40)) == [11, 12, 13, 14]
    assert ids((-99, 40)) == [13]
    assert ids((-100, 41)) == [14]


def test_cells_touched_includes_clipped_corner():
    # A single segment from the middle of one cell to the middle of the diagonal
    # neighbour, passing through a third cell on the way.
    line = np.array([[-10050000, 4050000], [-9950000, 4170000]])
    assert tiles.cells_touched(line) == {(-101, 40), (-101, 41), (-100, 41)}
    assert tiles.cells_touched(np.array([[-10050000, 4050000], [-10040000, 4060000]])) == {(-101, 40)}


def neighbour_network() -> Network:
    """A second region sharing tile (-101, 40): reaches 20 and 21 flow west out of it.

    Reach 21 is order 6, so it is in this region's trunk.
    """
    lines = {20: [(-100.6, 40.2), (-100.9, 40.2)], 21: [(-100.9, 40.2), (-101.4, 40.2)]}
    coords = [point for reach in (20, 21) for point in lines[reach]]
    return Network(
        linkno=np.array([20, 21]),
        downstream=np.array([1, NO_LINK]),
        downstream_linkno=np.array([21, -1]),
        order=np.array([5, 6], dtype=np.int16),
        length_m=np.array([25000, 42000], dtype=np.float32),
        area_km2=np.zeros(2, dtype=np.float32),
        offsets=np.array([0, 2, 4]),
        coords=np.round(np.array(coords) * COORD_SCALE).astype(np.int32),
        branch_parent=np.array([], dtype=np.int64),
        branch_offsets=np.array([0]),
        branch_coords=np.empty((0, 2), dtype=np.int32),
    )


def read_tile(root, tile):
    from raindrop_pipeline import container

    with open(tiles.tile_path(root, tile), "rb") as handle:
        return container.read(handle.read())


def test_boundary_tile_holds_both_regions(root):
    stats = tiles.write_region(neighbour_network(), 703, root)
    assert stats["tiles"] == 2 and stats["tiles_shared_with_other_regions"] == 1
    shared = read_tile(root, (-101, 40))
    assert shared.ids.tolist() == [10, 11, 20, 21]
    assert [shared.region_of(p) for p in range(4)] == [714, 714, 703, 703]
    assert read_tile(root, (-102, 40)).regions == [703]
    assert read_tile(root, (-100, 40)).regions == [714]


def test_building_regions_in_either_order_or_twice_gives_the_same_tiles(root, tmp_path):
    tiles.write_region(neighbour_network(), 703, root)
    first = read_tile(root, (-101, 40))
    # Again, the other way round, and each region a second time.
    other = str(tmp_path / "other")
    for _ in range(2):
        tiles.write_region(neighbour_network(), 703, other)
        tiles.write_region(network(), 714, other)
    second = read_tile(other, (-101, 40))
    assert second.ids.tolist() == first.ids.tolist()
    assert [second.region_of(p) for p in range(4)] == [first.region_of(p) for p in range(4)]
    assert second.downstream.tolist() == first.downstream.tolist()


def test_trace_from_boundary_tile_reads_only_its_own_regions_trunk(root):
    tiles.write_region(neighbour_network(), 703, root)
    west = tiles.TileTracer(root)
    reach, _, tile, _ = west.snap(-100.7, 40.21)
    assert [step[0] for step in west.trace(reach, tile)] == [20, 21]
    assert west.fetched == ["tiles/-101/40.bin", "trunk/703.bin"]
    east = tiles.TileTracer(root)
    reach, _, tile, _ = east.snap(-100.5, 40.5)
    assert [step[0] for step in east.trace(reach, tile)] == [10, 11, 12, 13]
    assert east.fetched == ["tiles/-101/40.bin", "trunk/714.bin"]


def test_lake_and_ending_flags_reach_tiles_trunk_and_tracer(tmp_path):
    net = network()  # reaches 10, 11, 12, 13, 14
    in_lake = np.array([False, True, True, False, False])
    ending = np.array([0, 0, 0, 1, 0], dtype=np.uint8)
    names = ["Unused River", "Lake Long", "Plum Creek", "Dead Sea"]
    name_index = np.array([2, 1, 1, -1, 2], dtype=np.int32)
    reservoir = np.array([False, True, True, False, False])
    # An ending name on a reach that ends nothing (the first) is not stored.
    ending_names = np.array([3, -1, -1, 3, -1], dtype=np.int32)
    tiles.write_region(net, 714, str(tmp_path), in_lake, ending, names, name_index, reservoir, ending_names)
    first = read_tile(str(tmp_path), (-101, 40))
    assert first.in_lake.tolist() == [False, True]
    assert first.names == ["Lake Long", "Plum Creek"]  # only the names this tile uses
    tracer = tiles.TileTracer(str(tmp_path))
    reach, _, tile, _ = tracer.snap(-100.5, 40.5)
    details = []
    path = tracer.trace(reach, tile, details)
    assert [step[0] for step in path] == [10, 11, 12, 13]
    # Reaches 12 and 13 are read from the trunk.
    assert details == [
        (False, 0, "Plum Creek", False, None), (True, 0, "Lake Long", True, None), (True, 0, "Lake Long", True, None),
        (False, 1, None, False, "Dead Sea"),
    ]
