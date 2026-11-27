import numpy as np
import pytest

from raindrop_pipeline import names
from raindrop_pipeline.names import NO_NAME
from raindrop_pipeline.network import COORD_SCALE, NO_LINK, Network

KM = 1 / 111.195  # one kilometre in degrees of latitude


def make_network(reaches: dict) -> Network:
    """`reaches` maps id -> (points lon/lat, downstream id or None, order, area km2)."""
    ids = sorted(reaches)
    coords, offsets = [], [0]
    for reach in ids:
        coords.extend(reaches[reach][0])
        offsets.append(len(coords))
    downstream = [reaches[r][1] for r in ids]
    lengths = []
    for reach in ids:
        pts = np.array(reaches[reach][0])
        step = np.diff(pts, axis=0) * [np.cos(np.radians(pts[0, 1])), 1]
        lengths.append(np.hypot(step[:, 0], step[:, 1]).sum() / KM * 1000)
    return Network(
        linkno=np.array(ids),
        downstream=np.array([ids.index(d) if d is not None else NO_LINK for d in downstream]),
        downstream_linkno=np.array([d if d is not None else -1 for d in downstream]),
        order=np.array([reaches[r][2] for r in ids], dtype=np.int16),
        length_m=np.array(lengths, dtype=np.float32),
        area_km2=np.array([reaches[r][3] for r in ids], dtype=np.float32),
        offsets=np.array(offsets),
        coords=np.round(np.array(coords) * COORD_SCALE).astype(np.int32),
        branch_parent=np.array([], dtype=np.int64),
        branch_offsets=np.array([0]),
        branch_coords=np.empty((0, 2), dtype=np.int32),
    )


def river(first_id: int, count: int, start, step, joins=None, order=6, area=1000.0, points=6) -> dict:
    """A chain of straight reaches, each `step` (degrees lon, lat) long, flowing from `start`."""
    reaches = {}
    for i in range(count):
        a = np.array(start) + np.array(step) * i
        line = [tuple(a + np.array(step) * t) for t in np.linspace(0, 1, points)]
        nxt = first_id + i + 1 if i < count - 1 else joins
        reaches[first_id + i] = (line, nxt, order, area + i)
    return reaches


# The equator keeps a degree of longitude equal to a degree of latitude.
EAST_5KM = (5 * KM, 0.0)


def main_river(count=12) -> dict:
    """Reaches 100.. flowing east along the equator from longitude 10, 5 km each."""
    return river(100, count, (10.0, 0.0), EAST_5KM)


def test_build_lines_adds_points_and_directions():
    lines = names.build_lines([("Amber", np.array([[10.0, 0.0], [10.0 + 10 * KM, 0.0]]))], step_km=0.5)
    assert len(lines.points) in (21, 22)  # 10 km in steps of at most 0.5 km
    assert (np.diff(lines.points[:, 0]) <= 0.5 * KM + 1e-9).all()
    assert lines.points[0].tolist() == [10.0, 0.0] and lines.points[-1, 0] == pytest.approx(10.0 + 10 * KM)
    assert np.allclose(lines.directions, [1.0, 0.0])
    assert lines.names == ["Amber"] and set(lines.name_index.tolist()) == {0}


def test_build_lines_shares_a_name_between_lines_and_skips_single_points():
    lines = names.build_lines(
        [
            ("Amber", np.array([[10.0, 0.0], [10.1, 0.0]])),
            ("Birch", np.array([[20.0, 5.0], [20.0, 5.1]])),
            ("Amber", np.array([[10.1, 0.0], [10.2, 0.0]])),
            ("Cedar", np.array([[30.0, 0.0]])),
        ]
    )
    assert lines.names == ["Amber", "Birch"]
    north = lines.directions[lines.name_index == 1]
    assert np.allclose(north, [0.0, 1.0])


def test_nearest_line_point_searches_neighbouring_cells():
    # The line lies just east of a grid line at longitude 10.0; the query is just west of it.
    lines = names.build_lines([("Amber", np.array([[10.001, 0.5], [10.001, 0.6]]))])
    km, index = names.nearest_line_point(lines, np.array([[9.999, 0.55], [9.5, 0.55], [50.0, 50.0]]))
    # 0.22 km east; the nearest of the line's points may be up to half a step along it.
    assert 0.22 <= km[0] < 0.34
    assert lines.names[lines.name_index[index[0]]] == "Amber"
    assert np.isinf(km[1]) and index[1] == -1
    assert np.isinf(km[2]) and index[2] == -1


def test_vote_names_a_reach_along_the_line_but_not_one_crossing_it():
    reaches = main_river(4)
    # A 40 km stream crossing the line at right angles: only its middle is near it.
    reaches[500] = ([(10.02, y * KM) for y in range(-20, 21, 5)], None, 2, 5.0)
    # A stream running beside the line, 5 km away: out of tolerance.
    reaches[600] = ([(10.0, 5 * KM), (10.1, 5 * KM)], None, 2, 5.0)
    net = make_network(reaches)
    # The named line sits 1 km north of the river, as a coarser map would have it.
    lines = names.build_lines([("Amber", np.array([[9.9, KM], [10.3, KM]]))])
    voted = names.vote_names(net, lines)
    assert voted.tolist() == [0, 0, 0, 0, NO_NAME, NO_NAME]


def test_main_chains_follow_the_larger_tributary():
    reaches = main_river(4)  # 100 -> 101 -> 102 -> 103
    reaches.update(river(200, 2, (10.05, 0.2), (0.0, -0.1), joins=102, order=4, area=50.0))
    # A tributary larger than the river above the junction: the chain turns up it.
    reaches.update(river(300, 2, (10.2, -0.2), (0.0, 0.1), joins=103, order=7, area=5000.0))
    net = make_network(reaches)
    chains = sorted([net.linkno[chain].tolist() for chain in names.main_chains(net)])
    assert chains == [[102, 101, 100], [103, 301, 300], [201, 200]]


def smooth(net, by_id: dict, **limits) -> dict:
    given = np.array([by_id.get(int(reach), NO_NAME) for reach in net.linkno], dtype=np.int32)
    result = names.smooth_along_chains(net, given, **limits)
    return {int(reach): int(name) for reach, name in zip(net.linkno, result) if name != NO_NAME}


def test_short_foreign_stretch_inside_a_river_takes_the_rivers_name():
    net = make_network(main_river(12))
    voted = {reach: 0 for reach in range(100, 112)}
    voted[105] = 7  # a tributary's line was nearer for one 5 km reach
    assert smooth(net, voted) == {reach: 0 for reach in range(100, 112)}


def test_unnamed_gap_is_filled_only_when_short():
    net = make_network(main_river(24))
    voted = {reach: 0 for reach in range(100, 124)}
    for reach in (104, 105, 106):  # 15 km
        del voted[reach]
    for reach in range(110, 119):  # 45 km
        del voted[reach]
    result = smooth(net, voted)
    assert all(result.get(reach) == 0 for reach in (104, 105, 106))
    assert all(reach not in result for reach in range(110, 119))


def test_two_long_stretches_keep_their_own_names():
    net = make_network(main_river(12))
    voted = {reach: (0 if reach < 106 else 1) for reach in range(100, 112)}
    assert smooth(net, voted) == voted


def test_short_stretch_at_a_chain_end_takes_the_neighbouring_name_or_none():
    net = make_network(main_river(12))
    voted = {reach: 0 for reach in range(100, 111)}
    voted[111] = 7  # the last reach before the junction picked up the other river's name
    assert smooth(net, voted) == {reach: 0 for reach in range(100, 112)}
    # A short named stretch with nothing named beside it is not believable.
    assert smooth(net, {105: 3}) == {}


def test_river_keeps_its_name_to_the_end_of_the_network():
    net = make_network(main_river(12))
    voted = {reach: 0 for reach in range(100, 109)}  # the last 15 km have no line
    assert smooth(net, voted) == {reach: 0 for reach in range(100, 112)}
    # But not when the unnamed stretch is long, or when the chain joins another river.
    assert smooth(net, {reach: 0 for reach in range(100, 103)}, max_gap_km=40.0) == {100: 0, 101: 0, 102: 0}


def test_name_of_the_larger_river_does_not_stay_on_a_side_stream():
    reaches = main_river(12)
    # A 20 km side stream flowing beside the river and joining it at reach 108.
    reaches.update(river(200, 4, (10.1, 2 * KM), EAST_5KM, joins=108, order=2, area=20.0))
    net = make_network(reaches)
    voted = {reach: 0 for reach in range(100, 112)}
    voted.update({200: 0, 201: 0, 202: 0, 203: 0})
    assert smooth(net, voted) == {reach: 0 for reach in range(100, 112)}


def test_upper_river_keeps_its_name_where_a_larger_tributary_joins():
    # Like the Mississippi above the Missouri: the smaller branch carries the name on.
    reaches = river(100, 6, (10.0, 0.0), EAST_5KM, order=7, area=9000.0)  # "Missouri", then the joined river
    reaches.update(river(200, 3, (10.0 + 15 * KM, 15 * KM), (0.0, -5 * KM), joins=103, order=6, area=3000.0))
    net = make_network(reaches)
    voted = {100: 1, 101: 1, 102: 1, 103: 0, 104: 0, 105: 0, 200: 0, 201: 0, 202: 0}
    assert smooth(net, voted) == voted


def test_river_keeps_its_name_below_a_larger_tributary_despite_a_stray_vote_at_the_junction():
    # The named river (200..) is the smaller branch where it meets a larger one (100..102),
    # and carries its name on below (103..). Its last reach picked up another line's name.
    reaches = river(100, 6, (10.0, 0.0), EAST_5KM, order=7, area=9000.0)
    reaches.update(river(200, 4, (10.0 + 15 * KM, 20 * KM), (0.0, -5 * KM), joins=103, order=6, area=3000.0))
    net = make_network(reaches)
    voted = {100: 1, 101: 1, 102: 1, 103: 0, 104: 0, 105: 0, 200: 0, 201: 0, 202: 0, 203: 1}
    assert smooth(net, voted)[203] == 0
    # The same with nothing voted on the reach before it.
    del voted[202]
    result = smooth(net, voted)
    assert result[203] == 0 and result[202] == 0
    # An unnamed last reach is filled the same way.
    del voted[203]
    assert smooth(net, {**voted, 202: 0})[203] == 0


def test_coverage_by_order():
    reaches = main_river(4)
    reaches.update(river(200, 2, (10.05, 0.2), (0.0, -0.1), joins=102, order=3, area=50.0))
    net = make_network(reaches)
    named = np.array([True, True, True, False, True, False])
    rows = names.coverage_by_order(net, named)
    assert [(order, count) for order, count, _, _ in rows] == [(3, 2), (6, 4)]
    assert rows[0][2] == pytest.approx(0.5) and rows[1][2] == pytest.approx(0.75)
    assert rows[1][3] == pytest.approx(0.75, abs=0.01)


# --- Gazetteer points ---


def test_river_key_ignores_generic_words_punctuation_and_abbreviations():
    assert names.river_key("St. Croix River") == names.river_key("Saint Croix") == "saintcroix"
    assert names.same_river("Platte", "Platte River")
    assert names.same_river("Elk Horn", "Elkhorn River")
    assert names.same_river("S.  Fk.  Solomon", "South Fork Solomon River")
    assert not names.same_river("S.  Fk.  Solomon", "North Fork Solomon River")
    assert not names.same_river("Platte", "North Platte River")
    assert not names.same_river("River", "Creek")  # nothing left to compare


def river_with_tributary() -> dict:
    """Reaches 100..105 flow east; 200..202 come from the north and join at the top of 103."""
    reaches = river(100, 6, (10.0, 0.0), EAST_5KM, order=6, area=1000.0)
    reaches.update(river(200, 3, (10.0 + 15 * KM, 15 * KM), (0.0, -5 * KM), joins=103, order=3, area=50.0))
    return reaches


JUNCTION = (10.0 + 15 * KM, 0.0)
RIVER_END = (10.0 + 30 * KM, 0.0)
NO_LINES = names.build_lines([])


def point_names(net, points, line_by_id=None, lines=NO_LINES, **options):
    """Run `match_points`; `points` maps (lon, lat) -> name. Returns ({reach id: (name, source)}, stats)."""
    line_names = np.array([(line_by_id or {}).get(int(reach), NO_NAME) for reach in net.linkno], dtype=np.int32)
    where = np.array(list(points), dtype=np.float64).reshape(-1, 2)
    result, stats = names.match_points(net, line_names, lines, where, list(points.values()), **options)
    named = {
        int(reach): (result.names[result.index[i]], int(result.source[i]))
        for i, reach in enumerate(net.linkno)
        if result.index[i] != NO_NAME
    }
    return named, stats


def test_point_at_a_junction_names_the_smaller_stream_up_to_its_head():
    net = make_network(river_with_tributary())
    named, stats = point_names(net, {JUNCTION: "Elm Creek"})
    assert named == {reach: ("Elm Creek", names.SOURCE_POINT) for reach in (200, 201, 202)}
    assert stats["at_a_reach_end"] == 1 and stats["named_stream"] == 1


def test_point_away_from_any_reach_end_names_nothing():
    net = make_network(river_with_tributary())
    middle_of_reach = (10.0 + 12.5 * KM, 0.0)  # a stream too small to be in the network joins here
    beside_junction = (JUNCTION[0], -1 * KM)
    named, stats = point_names(net, {middle_of_reach: "Ash Creek", beside_junction: "Oak Creek"})
    assert named == {} and stats["at_a_reach_end"] == 0


def test_point_where_one_reach_simply_follows_another_names_nothing():
    net = make_network(river_with_tributary())
    between_200_and_201 = (10.0 + 15 * KM, 10 * KM)
    named, _ = point_names(net, {between_200_and_201: "Ash Creek"})
    assert named == {}


def test_line_name_gets_its_full_name_from_a_point_near_its_mouth():
    net = make_network(river_with_tributary())
    lines = names.build_lines([("Amber", np.array([[10.0, 0.0], [10.3, 0.0]]))])
    on_river = {reach: 0 for reach in range(100, 106)}
    mouth_as_mapped = (RIVER_END[0] + 4 * KM, 2 * KM)  # a wide estuary: kilometres from the network's end
    named, stats = point_names(
        net, {mouth_as_mapped: "Amber River", JUNCTION: "Elm Creek", (JUNCTION[0], 0.001): "Amber River"}, on_river, lines
    )
    assert all(named[reach] == ("Amber River", names.SOURCE_LINE_AND_POINT) for reach in range(100, 106))
    # The river's own name, listed again at the junction, is not mistaken for the tributary's.
    assert all(named[reach] == ("Elm Creek", names.SOURCE_POINT) for reach in (200, 201, 202))
    assert stats["confirmed_line"] == 1 and stats["ambiguous"] == 0


def test_line_name_stays_bare_without_a_matching_point_nearby():
    net = make_network(river_with_tributary())
    lines = names.build_lines([("Amber", np.array([[10.0, 0.0], [10.3, 0.0]]))])
    far = (RIVER_END[0] + 30 * KM, 0.0)
    named, _ = point_names(net, {far: "Amber River", RIVER_END: "Birch River"}, {r: 0 for r in range(100, 106)}, lines)
    assert all(named[reach] == ("Amber", names.SOURCE_LINE) for reach in range(100, 106))


def forked_stream(north_area=90.0) -> dict:
    """Reaches 400, 401 flow east to the end of the network; 410.. from the north and 420.. from the south form 400."""
    reaches = river(400, 2, (20.0, 0.0), EAST_5KM, order=4, area=200.0)
    reaches.update(river(410, 2, (20.0, 10 * KM), (0.0, -5 * KM), joins=400, order=3, area=north_area))
    reaches.update(river(420, 2, (20.0, -10 * KM), (0.0, 5 * KM), joins=400, order=3, area=100.0))
    return reaches


FORK = (20.0, 0.0)
STREAM_END = (20.0 + 10 * KM, 0.0)


def test_two_forks_are_told_apart_by_compass_words():
    net = make_network(forked_stream())
    named, stats = point_names(
        net,
        {STREAM_END: "Elm Creek", FORK: "South Fork Elm Creek", (FORK[0], 0.0005): "North Fork Elm Creek"},
    )
    assert {reach: name for reach, (name, _) in named.items()} == {
        400: "Elm Creek", 401: "Elm Creek",
        410: "North Fork Elm Creek", 411: "North Fork Elm Creek",
        420: "South Fork Elm Creek", 421: "South Fork Elm Creek",
    }
    assert stats["by_compass"] == 2


def test_two_unrelated_names_at_one_junction_are_left_out_and_block_the_name_below():
    net = make_network(forked_stream())
    named, stats = point_names(net, {STREAM_END: "Elm Creek", FORK: "Bear Creek", (FORK[0], 0.0005): "Elk Creek"})
    assert sorted(named) == [400, 401]
    assert stats["ambiguous"] == 2


def test_name_stops_below_an_even_fork_but_passes_a_minor_tributary():
    even, stats = point_names(make_network(forked_stream()), {STREAM_END: "Elm Creek"})
    assert sorted(even) == [400, 401] and stats["stopped_at_even_fork"] == 1
    minor, stats = point_names(make_network(forked_stream(north_area=10.0)), {STREAM_END: "Elm Creek"})
    assert sorted(minor) == [400, 401, 420, 421] and stats["stopped_at_even_fork"] == 0


def test_name_reaches_combines_lines_and_points():
    net = make_network(river_with_tributary())
    lines = names.build_lines([("Amber", np.array([[9.9, KM], [10.4, KM]]))])
    result, _ = names.name_reaches(net, lines, np.array([JUNCTION, RIVER_END]), ["Elm Creek", "Amber River"])
    by_id = {int(reach): result.names[result.index[i]] for i, reach in enumerate(net.linkno)}
    assert by_id == {**{r: "Amber River" for r in range(100, 106)}, **{r: "Elm Creek" for r in (200, 201, 202)}}


def test_display_name_uses_the_full_name_or_adds_river():
    full = {"Platte": "Platte River", "Tug Fk.": "Tug Fork"}
    assert names.display_name("Platte", full) == "Platte River"
    assert names.display_name("Tug Fk.", full) == "Tug Fork"
    assert names.display_name("Mississippi", {}) == "Mississippi River"
    assert names.display_name("Rio Grande", {}) == "Rio Grande"
    assert names.display_name("Cache la Poudre", {}) == "Cache la Poudre River"
    assert names.display_name("Cherry Creek", {}) == "Cherry Creek"


def test_full_line_names_takes_the_most_common_full_name_of_the_same_river(tmp_path):
    import zipfile

    from test_shapefile import dbf_bytes, shp_bytes

    records = [
        ("Colorado", "Colorado River"), ("Colorado", "Colorado River"), ("Colorado", "Rio Colorado"),
        ("Oconee", "North Oconee Creek"),  # another river
        ("San Juan", "San Juan"), ("Bryant", ""),
    ]
    path = str(tmp_path / "rivers.zip")
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("rivers.shp", shp_bytes([[[(0.0, 0.0), (1.0, 1.0)]]] * len(records)))
        archive.writestr("rivers.dbf", dbf_bytes([("name", 20), ("name_full", 30)], records))
    assert names.full_line_names([path]) == {"Colorado": "Colorado River"}


def test_labels_show_line_names_in_full_and_give_lake_reaches_the_lake_name():
    river_names = names.ReachNames(
        ["Platte", "Plum Creek"],
        np.array([0, 0, 0, 1, names.NO_NAME, 0], dtype=np.int32),
        np.array([names.SOURCE_LINE, names.SOURCE_LINE, names.SOURCE_LINE_AND_POINT, names.SOURCE_POINT, names.SOURCE_NONE, names.SOURCE_LINE], dtype=np.uint8),
    )
    in_lake = np.array([False, True, False, False, False, True])
    table, index = names.labels(river_names, {"Platte": "Platte River"}, in_lake, ["Lake Long"], np.array([-1, 0, -1, -1, -1, -1]))
    shown = [None if at == names.NO_NAME else table[at] for at in index.tolist()]
    # Reach 2's name was confirmed by a point and is kept as that point spelled it.
    assert shown == ["Platte River", "Lake Long", "Platte", "Plum Creek", None, None]
    table, index = names.labels(river_names, {})
    assert [None if at == names.NO_NAME else table[at] for at in index.tolist()][:2] == ["Platte River", "Platte River"]
