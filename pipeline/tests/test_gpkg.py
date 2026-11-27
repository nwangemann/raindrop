import struct

import numpy as np
import pytest

from raindrop_pipeline import gpkg


def header(envelope_code: int = 0) -> bytes:
    flags = 0x01 | (envelope_code << 1)
    return b"GP" + bytes([0, flags]) + struct.pack("<i", 3857) + b"\0" * gpkg._ENVELOPE_BYTES[envelope_code]


def linestring(points, code: int = 2) -> bytes:
    dims = len(points[0])
    body = b"".join(struct.pack("<" + "d" * dims, *p) for p in points)
    return b"\x01" + struct.pack("<II", code, len(points)) + body


def test_linestring_without_envelope():
    lines = gpkg.decode_lines(header() + linestring([(1.0, 2.0), (3.0, 4.0)]))
    assert len(lines) == 1
    assert lines[0].tolist() == [[1.0, 2.0], [3.0, 4.0]]


def test_linestring_with_envelope():
    lines = gpkg.decode_lines(header(1) + linestring([(1.0, 2.0), (3.0, 4.0), (5.0, 6.0)]))
    assert lines[0].shape == (3, 2)


def test_linestring_z_drops_height():
    blob = header() + linestring([(1.0, 2.0, 9.0), (3.0, 4.0, 9.0)], code=1002)
    assert gpkg.decode_lines(blob)[0].tolist() == [[1.0, 2.0], [3.0, 4.0]]


def test_multilinestring():
    parts = linestring([(0.0, 0.0), (1.0, 1.0)]) + linestring([(2.0, 2.0), (3.0, 3.0)])
    blob = header(1) + b"\x01" + struct.pack("<II", 5, 2) + parts
    lines = gpkg.decode_lines(blob)
    assert [line.tolist() for line in lines] == [[[0.0, 0.0], [1.0, 1.0]], [[2.0, 2.0], [3.0, 3.0]]]


def test_rejects_non_geopackage_blob():
    with pytest.raises(ValueError):
        gpkg.decode_lines(b"XX" + b"\0" * 20)


def test_rejects_polygon():
    with pytest.raises(ValueError):
        gpkg.decode_lines(header() + b"\x01" + struct.pack("<I", 3))


def test_mercator_to_lonlat():
    xy = np.array([[0.0, 0.0], [-10169102.4, 4865942.3]])
    lonlat = gpkg.mercator_to_lonlat(xy)
    assert lonlat[0].tolist() == pytest.approx([0.0, 0.0], abs=1e-9)
    # A point near St. Louis.
    assert lonlat[1].tolist() == pytest.approx([-91.35, 40.0], abs=0.01)
