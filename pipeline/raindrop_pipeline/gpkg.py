"""Minimal GeoPackage reader using only sqlite3 and numpy.

A GeoPackage is an SQLite file. Each geometry is a blob: a small GeoPackage
header followed by standard WKB. Only the geometry types river data uses are
decoded here (Point, LineString, MultiLineString), in 2D or with Z.
"""

from __future__ import annotations

import sqlite3
import struct

import numpy as np

EARTH_RADIUS_M = 6378137.0

# Envelope size in bytes for each envelope indicator code in the header flags.
_ENVELOPE_BYTES = {0: 0, 1: 32, 2: 48, 3: 48, 4: 64}


def connect(path: str) -> sqlite3.Connection:
    """Open a GeoPackage read-only."""
    return sqlite3.connect(f"file:{path}?mode=ro", uri=True)


def feature_tables(db: sqlite3.Connection) -> list[tuple[str, int]]:
    """Return (table name, srs id) for every feature table."""
    return [
        (name, srs)
        for name, srs in db.execute(
            "select table_name, srs_id from gpkg_contents where data_type = 'features'"
        )
    ]


def geometry_column(db: sqlite3.Connection, table: str) -> str:
    row = db.execute(
        "select column_name from gpkg_geometry_columns where table_name = ?", (table,)
    ).fetchone()
    if row is None:
        raise ValueError(f"{table} has no geometry column")
    return row[0]


def wkb_offset(blob: bytes) -> int:
    """Return where the WKB starts inside a GeoPackage geometry blob."""
    if blob[:2] != b"GP":
        raise ValueError("not a GeoPackage geometry blob")
    flags = blob[3]
    envelope = (flags >> 1) & 0x07
    if envelope not in _ENVELOPE_BYTES:
        raise ValueError(f"invalid envelope code {envelope}")
    return 8 + _ENVELOPE_BYTES[envelope]


def _read_header(blob: bytes, pos: int) -> tuple[str, int, int, int]:
    """Read a WKB geometry header. Returns (endian, base type, dimensions, new pos)."""
    endian = "<" if blob[pos] == 1 else ">"
    (code,) = struct.unpack_from(endian + "I", blob, pos + 1)
    dims = 2
    # EWKB flags (PostGIS style) or ISO codes (1000 = Z, 2000 = M, 3000 = ZM).
    if code & 0x80000000:
        dims += 1
    if code & 0x40000000:
        dims += 1
    code &= 0x0FFFFFFF
    if code >= 3000:
        dims, code = 4, code - 3000
    elif code >= 2000:
        dims, code = 3, code - 2000
    elif code >= 1000:
        dims, code = 3, code - 1000
    return endian, code, dims, pos + 5


def _read_points(blob: bytes, pos: int, endian: str, dims: int) -> tuple[np.ndarray, int]:
    (count,) = struct.unpack_from(endian + "I", blob, pos)
    pos += 4
    coords = np.frombuffer(blob, dtype=endian + "f8", count=count * dims, offset=pos)
    return coords.reshape(count, dims)[:, :2], pos + count * dims * 8


def decode_lines(blob: bytes) -> list[np.ndarray]:
    """Decode a LineString or MultiLineString blob into arrays of (x, y)."""
    pos = wkb_offset(blob)
    endian, kind, dims, pos = _read_header(blob, pos)
    if kind == 2:
        points, _ = _read_points(blob, pos, endian, dims)
        return [points]
    if kind == 5:
        (parts,) = struct.unpack_from(endian + "I", blob, pos)
        pos += 4
        lines = []
        for _ in range(parts):
            part_endian, part_kind, part_dims, pos = _read_header(blob, pos)
            if part_kind != 2:
                raise ValueError(f"unexpected part type {part_kind}")
            points, pos = _read_points(blob, pos, part_endian, part_dims)
            lines.append(points)
        return lines
    raise ValueError(f"unsupported geometry type {kind}")


def mercator_to_lonlat(xy: np.ndarray) -> np.ndarray:
    """Convert Web Mercator (EPSG:3857) metres to (longitude, latitude) degrees."""
    lon = np.degrees(xy[:, 0] / EARTH_RADIUS_M)
    lat = np.degrees(2.0 * np.arctan(np.exp(xy[:, 1] / EARTH_RADIUS_M)) - np.pi / 2.0)
    return np.column_stack([lon, lat])


def decode_polygons(blob: bytes) -> list[list[np.ndarray]]:
    """Decode a Polygon or MultiPolygon blob into polygons, each a list of rings of (x, y).

    The first ring of a polygon is its outline; any others are holes.
    """
    pos = wkb_offset(blob)

    def polygon(pos: int, endian: str, dims: int) -> tuple[list[np.ndarray], int]:
        (ring_count,) = struct.unpack_from(endian + "I", blob, pos)
        pos += 4
        rings = []
        for _ in range(ring_count):
            ring, pos = _read_points(blob, pos, endian, dims)
            rings.append(ring)
        return rings, pos

    endian, kind, dims, pos = _read_header(blob, pos)
    if kind == 3:
        return [polygon(pos, endian, dims)[0]]
    if kind == 6:
        (parts,) = struct.unpack_from(endian + "I", blob, pos)
        pos += 4
        polygons = []
        for _ in range(parts):
            part_endian, part_kind, part_dims, pos = _read_header(blob, pos)
            if part_kind != 3:
                raise ValueError(f"unexpected part type {part_kind}")
            rings, pos = polygon(pos, part_endian, part_dims)
            polygons.append(rings)
        return polygons
    raise ValueError(f"unsupported geometry type {kind}")
