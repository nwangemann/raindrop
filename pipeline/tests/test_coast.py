import zipfile

import numpy as np

from raindrop_pipeline import coast

from test_names import EAST_5KM, KM, make_network, river
from test_shapefile import dbf_bytes, shp_bytes


def coastline_zip(tmp_path, lines) -> str:
    path = str(tmp_path / "coastline.zip")
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("coastline.shp", shp_bytes([[line] for line in lines]))
        archive.writestr("coastline.dbf", dbf_bytes([("featurecla", 12)], [("Coastline",)] * len(lines)))
    return path


def test_network_ending_near_the_coast_reaches_the_sea(tmp_path):
    # Two rivers of three 5 km reaches flowing east from longitude 10, one at the equator and one 1 degree north.
    reaches = river(100, 3, (10.0, 0.0), EAST_5KM)
    reaches.update(river(200, 3, (10.0, 1.0), EAST_5KM))
    net = make_network(reaches)
    # A coast running north to south 3 km beyond the first river's end, drawn with two far-apart vertices,
    # and stopping well short of the second river.
    shore = 10.0 + 18 * KM
    path = coastline_zip(tmp_path, [[(shore, -0.5), (shore, 0.5)], [(100.0, 50.0), (101.0, 50.0)]])
    coastline = coast.coastline_for(net, path)
    assert len(coastline.names) == 1  # the far line is outside the region's box
    at_sea = coast.reaches_the_sea(net, coastline)
    assert sorted(int(reach) for reach, flag in zip(net.linkno, at_sea) if flag) == [102]
    assert sorted(net.linkno[coast.network_ends(net)].tolist()) == [102, 202]
    assert not coast.reaches_the_sea(net, coastline, coast_km=2.0).any()


def test_sea_is_found_in_widening_rings_around_the_mouth(tmp_path):
    from raindrop_pipeline import lakes

    reaches = river(100, 3, (10.0, 0.0), EAST_5KM)  # ends 15 km east of longitude 10
    reaches.update(river(200, 3, (10.0, 1.0), EAST_5KM))
    reaches.update(river(300, 3, (10.0, 5.0), EAST_5KM))
    net = make_network(reaches)
    at_sea = np.isin(net.linkno, [102, 202, 302])

    def box(west, south, east, north):
        return np.array([(west, south), (east, south), (east, north), (west, north), (west, south)])

    seas = [
        # Begins 10 km beyond the first mouth: found on the 15 km ring.
        lakes.NamedOutline("East Sea", False, [box(10.0 + 25 * KM, -0.5, 12.0, 0.5)]),
        # A small bay right at the second mouth, inside a larger gulf: the mouth itself is in the bay.
        lakes.NamedOutline("Little Bay", False, [box(10.0 + 14 * KM, 1.0 - 1 * KM, 10.0 + 16 * KM, 1.0 + 1 * KM)]),
        lakes.NamedOutline("Wide Gulf", False, [box(10.0 + 14 * KM, 0.7, 12.0, 1.3)]),
    ]
    found, index = coast.sea_names(net, at_sea, seas)
    by_reach = {int(reach): found[at] for reach, at in zip(net.linkno, index) if at >= 0}
    assert by_reach == {102: "East Sea", 202: "Little Bay"}  # nothing within 30 km of the third mouth
    none_found, none_index = coast.sea_names(net, np.zeros(len(net), dtype=bool), seas)
    assert none_found == [] and (none_index == -1).all()


def test_load_seas_prefers_the_english_name(tmp_path):
    ring = [(0.0, 0.0), (0.0, 1.0), (1.0, 1.0), (1.0, 0.0), (0.0, 0.0)]
    path = str(tmp_path / "seas.zip")
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("seas.shp", shp_bytes([[ring], [ring], [ring]], kind=5))
        archive.writestr(
            "seas.dbf",
            dbf_bytes([("name", 24), ("name_en", 24)], [("Golfo de California", "Gulf of California"), ("Dead Sea", ""), ("", "")]),
        )
    assert [sea.name for sea in coast.load_seas(path)] == ["Gulf of California", "Dead Sea"]
