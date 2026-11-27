import os
import struct
import zipfile

import numpy as np
import pytest

from raindrop_pipeline import shapefile


def shp_bytes(shapes, kind=3) -> bytes:
    """A `.shp` file. Each shape is a list of parts (lists of (x, y)), or None for a null shape."""
    body = b""
    for number, parts in enumerate(shapes, start=1):
        if parts is None:
            content = struct.pack("<i", 0)
        else:
            points = [point for part in parts for point in part]
            firsts = np.cumsum([0] + [len(part) for part in parts[:-1]]).tolist()
            content = struct.pack("<i4d2i", kind, 0, 0, 0, 0, len(parts), len(points))
            content += struct.pack(f"<{len(parts)}i", *firsts)
            content += b"".join(struct.pack("<2d", *point) for point in points)
            if kind == 13:  # Z range and values, which the reader must skip
                content += struct.pack(f"<{2 + len(points)}d", *([0.0] * (2 + len(points))))
        body += struct.pack(">ii", number, len(content) // 2) + content
    header = struct.pack(">i", 9994) + bytes(20) + struct.pack(">i", (100 + len(body)) // 2)
    header += struct.pack("<ii", 1000, kind) + bytes(64)
    return header + body


def dbf_bytes(fields, records, encoding="utf-8", pad=b" ") -> bytes:
    """A `.dbf` table. `fields` is a list of (name, width)."""
    header_bytes = 32 + 32 * len(fields) + 1
    record_bytes = 1 + sum(width for _, width in fields)
    out = bytes([3, 121, 1, 1]) + struct.pack("<IHH", len(records), header_bytes, record_bytes) + bytes(20)
    for name, width in fields:
        out += name.encode("ascii").ljust(11, b"\0") + b"C" + bytes(4) + bytes([width]) + bytes(15)
    out += b"\r"
    for record in records:
        out += b" " + b"".join(value.encode(encoding).ljust(width, pad) for value, (_, width) in zip(record, fields))
    return out + b"\x1a"


LINES = [
    [[(-100.0, 40.0), (-99.5, 40.25), (-99.0, 40.5)]],
    None,
    [[(10.0, 5.0), (11.0, 6.0)], [(20.0, 5.0), (21.0, 6.0), (22.0, 7.0)]],
]
FIELDS = [("name", 12), ("featurecla", 16)]
RECORDS = [("Platte", "River"), ("", "River"), ("Niño", "Lake Centerline")]


def test_reads_lines_and_parts():
    shapes = shapefile.read_shapes(shp_bytes(LINES))
    assert [len(parts) for parts in shapes] == [1, 0, 2]
    assert shapes[0][0].tolist() == [[-100.0, 40.0], [-99.5, 40.25], [-99.0, 40.5]]
    assert shapes[2][1].tolist() == [[20.0, 5.0], [21.0, 6.0], [22.0, 7.0]]


def test_reads_lines_with_z_values():
    shapes = shapefile.read_shapes(shp_bytes(LINES, kind=13))
    assert shapes[2][0].tolist() == [[10.0, 5.0], [11.0, 6.0]]
    assert len(shapes) == 3


def test_reads_polygon_rings_as_parts():
    square, hole = [(0.0, 0.0), (0.0, 4.0), (4.0, 4.0), (4.0, 0.0), (0.0, 0.0)], [(1.0, 1.0), (2.0, 1.0), (2.0, 2.0), (1.0, 1.0)]
    shapes = shapefile.read_shapes(shp_bytes([[square, hole]], kind=5))
    assert [len(ring) for ring in shapes[0]] == [5, 4]
    assert shapes[0][1].tolist()[0] == [1.0, 1.0]


@pytest.mark.parametrize("pad", [b" ", b"\0"])
def test_reads_attributes_without_padding(pad):
    records = shapefile.read_attributes(dbf_bytes(FIELDS, RECORDS, pad=pad))
    assert records == [
        {"name": "Platte", "featurecla": "River"},
        {"name": "", "featurecla": "River"},
        {"name": "Niño", "featurecla": "Lake Centerline"},
    ]


def test_reads_zip_with_declared_encoding(tmp_path):
    path = str(tmp_path / "rivers.zip")
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("rivers.shp", shp_bytes(LINES))
        archive.writestr("rivers.dbf", dbf_bytes(FIELDS, RECORDS, encoding="latin-1"))
        archive.writestr("rivers.cpg", "ISO-8859-1")
        archive.writestr("rivers.README.html", "<html></html>")
    features = shapefile.read_zip(path)
    assert len(features) == 3
    assert features[2].attributes["name"] == "Niño" and len(features[2].parts) == 2
    assert features[1].parts == []


def test_rejects_bad_files(tmp_path):
    with pytest.raises(ValueError):
        shapefile.read_shapes(b"not a shapefile" * 10)
    with pytest.raises(ValueError):
        shapefile.read_shapes(shp_bytes(LINES)[:-8])
    with pytest.raises(ValueError):
        shapefile.read_shapes(shp_bytes([[[(0.0, 0.0)]]], kind=8))  # multipoint
    with pytest.raises(ValueError):
        shapefile.read_attributes(dbf_bytes(FIELDS, RECORDS)[:-20])
    path = str(tmp_path / "mismatch.zip")
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("a.shp", shp_bytes(LINES))
        archive.writestr("a.dbf", dbf_bytes(FIELDS, RECORDS[:2]))
    with pytest.raises(ValueError):
        shapefile.read_zip(path)


NATURAL_EARTH = os.path.join(os.path.dirname(__file__), "..", "data", "naturalearth")


@pytest.mark.skipif(
    not os.path.exists(os.path.join(NATURAL_EARTH, "ne_10m_rivers_lake_centerlines.zip")),
    reason="Natural Earth rivers not downloaded",
)
def test_reads_natural_earth_rivers():
    features = shapefile.read_zip(os.path.join(NATURAL_EARTH, "ne_10m_rivers_lake_centerlines.zip"))
    assert len(features) == 1473
    names = {feature.attributes["name"] for feature in features}
    assert {"Mississippi", "Missouri", "Congo", "Colorado"} <= names
    assert all(part.shape[1] == 2 for feature in features for part in feature.parts)
