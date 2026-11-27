import os

import numpy as np
import pytest

from raindrop_pipeline import lakes
from raindrop_pipeline.lakes import NO_LAKE, Lake
from raindrop_pipeline.network import load_cached

from test_names import EAST_5KM, KM, make_network, river


def box(west, south, east, north) -> np.ndarray:
    return np.array([(west, south), (east, south), (east, north), (west, north), (west, south)])


def test_contains_treats_islands_as_outside():
    lake = Lake(outlet=1, endorheic=False, inlets=[], rings=[box(0, 0, 4, 4), box(1, 1, 2, 2)])
    assert lake.contains(3.0, 3.0)
    assert not lake.contains(1.5, 1.5)  # on the island
    assert not lake.contains(5.0, 3.0)
    assert not lake.contains(3.0, -1.0)


def lake_on_a_river():
    """Reaches 100..107 flow east, 5 km each; a lake covers 102..104 and the first part of 105.

    Reach 200 is a tributary that enters the lake from the north; 300 joins the river below it.
    """
    reaches = river(100, 8, (10.0, 0.0), EAST_5KM)
    reaches.update(river(200, 2, (10.0 + 20 * KM, 12 * KM), (0.0, -6 * KM), joins=104, order=3, area=40.0))
    reaches.update(river(300, 1, (10.0 + 32 * KM, 5 * KM), (0.0, -5 * KM), joins=107, order=3, area=40.0))
    outline = box(10.0 + 10 * KM, -3 * KM, 10.0 + 26 * KM, 3 * KM)
    return make_network(reaches), outline


def in_lake_ids(net, lake_of) -> list:
    return sorted(int(reach) for reach, lake in zip(net.linkno, lake_of) if lake != NO_LAKE)


def test_reaches_between_inlets_and_outlet_inside_the_outline_are_in_the_lake():
    net, outline = lake_on_a_river()
    lake = Lake(outlet=105, endorheic=False, inlets=[102, 201, 999_999], rings=[outline])
    lake_of = lakes.reaches_in_lakes(net, [lake])
    # 105 leaves the lake: most of it is outside. 201 ends in the lake but its middle is on land.
    assert in_lake_ids(net, lake_of) == [102, 103, 104]
    assert set(lake_of[lake_of != NO_LAKE].tolist()) == {0}


def test_inlet_that_does_not_drain_to_the_outlet_is_ignored():
    net, outline = lake_on_a_river()
    lake = Lake(outlet=105, endorheic=False, inlets=[102, 300], rings=[box(10.0, -8 * KM, 10.5, 8 * KM)])
    # 300 joins below the outlet; its reach is inside this (oversized) outline but not on the way.
    assert 300 not in in_lake_ids(net, lakes.reaches_in_lakes(net, [lake]))


def test_lake_with_unknown_outlet_marks_nothing():
    net, outline = lake_on_a_river()
    lake = Lake(outlet=555, endorheic=False, inlets=[102], rings=[outline])
    assert in_lake_ids(net, lakes.reaches_in_lakes(net, [lake])) == []


def test_network_ending_inside_a_lake_ends_in_an_inland_lake():
    net, _ = lake_on_a_river()
    last_reaches = Lake(outlet=107, endorheic=True, inlets=[106], rings=[box(10.0 + 29 * KM, -3 * KM, 10.5, 3 * KM)])
    lake_of = lakes.reaches_in_lakes(net, [last_reaches])
    assert in_lake_ids(net, lake_of) == [106, 107]
    kinds = lakes.endings(net, [last_reaches], lake_of)
    assert {int(r): int(k) for r, k in zip(net.linkno, kinds) if k} == {107: lakes.ENDING_INLAND_LAKE}
    # A lake in the middle of the river ends nothing.
    net, outline = lake_on_a_river()
    middle = Lake(outlet=105, endorheic=False, inlets=[102], rings=[outline])
    assert not lakes.endings(net, [middle], lakes.reaches_in_lakes(net, [middle])).any()


DATA = os.path.join(os.path.dirname(__file__), "..", "data", "geoglows")


@pytest.mark.skipif(
    not (os.path.exists(os.path.join(DATA, "lakes_703.gpkg")) and os.path.exists(os.path.join(DATA, "streams_703.gpkg"))),
    reason="region 703 not downloaded",
)
def test_great_basin_lakes():
    net = load_cached(os.path.join(DATA, "streams_703.gpkg"))
    region_lakes = lakes.load_lakes(os.path.join(DATA, "lakes_703.gpkg"))
    assert len(region_lakes) == 52
    lake_of = lakes.reaches_in_lakes(net, region_lakes)
    kinds = lakes.endings(net, region_lakes, lake_of)

    def journey(lon, lat):
        reach, _ = net.nearest_reach(lon, lat)
        path = net.trace(reach)
        visited = []
        for index in path:
            if lake_of[index] != NO_LAKE and (not visited or visited[-1] != lake_of[index]):
                visited.append(int(lake_of[index]))
        return path, visited, int(kinds[path[-1]])

    # Provo: Utah Lake, then (down the Jordan) the Great Salt Lake, where it ends.
    path, visited, ending = journey(-111.6585, 40.2338)
    assert len(visited) == 2 and ending == lakes.ENDING_INLAND_LAKE
    assert lake_of[path[-1]] == visited[-1]
    # Salt Lake City ends in the same lake; Palm Springs in another (the Salton Sea).
    _, salt_lake_city, ending = journey(-111.891, 40.7608)
    assert salt_lake_city == visited[-1:] and ending == lakes.ENDING_INLAND_LAKE
    _, palm_springs, ending = journey(-116.54, 33.83)
    assert len(palm_springs) == 1 and palm_springs != salt_lake_city and ending == lakes.ENDING_INLAND_LAKE
    # Grand Junction: reservoirs on the Colorado (Powell, Mead, Mohave, Havasu among them), then the sea.
    _, colorado, ending = journey(-108.5506, 39.0639)
    assert len(colorado) >= 4 and ending == lakes.ENDING_UNKNOWN
    # Furnace Creek ends in Death Valley: a dry basin, no lake.
    _, death_valley, ending = journey(-116.87, 36.46)
    assert death_valley == [] and ending == lakes.ENDING_UNKNOWN
