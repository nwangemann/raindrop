"""Minimal shapefile reader using only the standard library and numpy.

Reads line and polygon features (with or without Z or M values) and their
attribute table, straight from the `.zip` a provider publishes. A shapefile is
a set of files with one stem: `.shp` holds the geometry, `.dbf` the attributes
(one fixed-width text record per feature, in the same order) and `.cpg` the
name of the text encoding.
"""

from __future__ import annotations

import struct
import zipfile
from dataclasses import dataclass

import numpy as np

_NULL = 0
# PolyLine, PolyLineZ, PolyLineM, then the same for Polygon. Both are stored the
# same way: a polygon's parts are its rings, outer rings clockwise and holes
# counter-clockwise, with no record of which hole belongs to which outer ring.
_POLYLINE_TYPES = {3, 13, 23, 5, 15, 25}


@dataclass
class Feature:
    parts: list[np.ndarray]  # each (n, 2) float64: x, y; the parts of a line or the rings of a polygon
    attributes: dict[str, str]


def read_shapes(shp: bytes) -> list[list[np.ndarray]]:
    """The parts of every line, or rings of every polygon, in a `.shp` file. A feature with no geometry has no parts."""
    if len(shp) < 100 or struct.unpack_from(">i", shp, 0)[0] != 9994:
        raise ValueError("not a shapefile")
    shapes = []
    pos = 100
    while pos < len(shp):
        (words,) = struct.unpack_from(">i", shp, pos + 4)
        start, pos = pos + 8, pos + 8 + 2 * words
        if pos > len(shp):
            raise ValueError("truncated shapefile")
        (kind,) = struct.unpack_from("<i", shp, start)
        if kind == _NULL:
            shapes.append([])
            continue
        if kind not in _POLYLINE_TYPES:
            raise ValueError(f"unsupported shape type {kind}")
        part_count, point_count = struct.unpack_from("<ii", shp, start + 36)
        firsts = list(struct.unpack_from(f"<{part_count}i", shp, start + 44))
        points = np.frombuffer(shp, dtype="<f8", count=2 * point_count, offset=start + 44 + 4 * part_count)
        points = points.reshape(-1, 2)
        bounds = firsts + [point_count]
        if bounds != sorted(bounds) or (firsts and firsts[0] != 0):
            raise ValueError("bad part offsets")
        shapes.append([points[a:b] for a, b in zip(bounds, bounds[1:])])
    return shapes


def read_attributes(dbf: bytes, encoding: str = "utf-8") -> list[dict[str, str]]:
    """Every record of a `.dbf` table as field name -> text, without padding."""
    count, header_bytes, record_bytes = struct.unpack_from("<IHH", dbf, 4)
    fields = []
    pos = 32
    while dbf[pos] != 0x0D:
        name = dbf[pos : pos + 11].split(b"\0")[0].decode("ascii")
        fields.append((name, dbf[pos + 16]))
        pos += 32
    if 1 + sum(width for _, width in fields) != record_bytes:
        raise ValueError("field widths do not add up to the record size")
    if header_bytes + count * record_bytes > len(dbf):
        raise ValueError("truncated attribute table")
    records = []
    for index in range(count):
        pos = header_bytes + index * record_bytes + 1  # skip the deletion flag
        record = {}
        for name, width in fields:
            record[name] = dbf[pos : pos + width].decode(encoding, "replace").strip(" \0")
            pos += width
        records.append(record)
    return records


def read_zip(path: str) -> list[Feature]:
    """Read the one shapefile inside a `.zip`."""
    with zipfile.ZipFile(path) as archive:
        stems = [name[:-4] for name in archive.namelist() if name.lower().endswith(".shp")]
        if len(stems) != 1:
            raise ValueError(f"expected one .shp in {path}, found {len(stems)}")
        names = set(archive.namelist())
        encoding = archive.read(stems[0] + ".cpg").decode("ascii").strip() if stems[0] + ".cpg" in names else "latin-1"
        shapes = read_shapes(archive.read(stems[0] + ".shp"))
        attributes = read_attributes(archive.read(stems[0] + ".dbf"), encoding)
    if len(shapes) != len(attributes):
        raise ValueError("geometry and attribute counts differ")
    return [Feature(parts, record) for parts, record in zip(shapes, attributes)]
