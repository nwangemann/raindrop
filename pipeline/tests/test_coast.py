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
