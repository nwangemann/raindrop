"""The binary file the app reads: a set of reaches with links and geometry.

Tiles and trunks share this layout (all integers little-endian; "varint" is
unsigned LEB128, "svarint" is zigzag then varint):

    magic        4 bytes  "RDRP"
    version      u8       2
    kind         u8       0 = tile, 1 = trunk
    regions      u8 n, then n * u16   source regions with reaches in this file
    origin       i32 lon, i32 lat     in units of 1e-5 degrees
    count        varint               number of reaches
    ids          count * varint       ascending; first absolute, then differences
    downstream   count * varint       0 = none, else zigzag(downstream id - id) + 1
    orders       count * u8           Strahler order
    lengths      count * varint       metres
    geometry     count lines, each:   varint n, then n * (svarint dlon, svarint dlat)
                                      first point relative to origin, rest to the previous point
    branches     varint m, then m * (varint reach position, line as above)

Reaches are sorted by id so a reader can binary-search them. Every line runs
upstream to downstream. A branch is a headwater stream that flows into the
upstream end of the reach at the given position; it has no id of its own.
"""

from __future__ import annotations

import struct
from dataclasses import dataclass, field

import numpy as np

from . import encode

MAGIC = b"RDRP"
VERSION = 2
KIND_TILE = 0
KIND_TRUNK = 1
QUANTUM = 1e-5  # degrees per coordinate unit
NO_DOWNSTREAM = -1


@dataclass
class Reaches:
    kind: int
    regions: list[int]
    origin: tuple[int, int]
    ids: np.ndarray  # int64, ascending
    downstream: np.ndarray  # int64 id, or NO_DOWNSTREAM
    orders: np.ndarray  # uint8
    lengths_m: np.ndarray  # int64
    lines: list[np.ndarray]  # each (n, 2) int64 in coordinate units, absolute
    branches: list[tuple[int, np.ndarray]] = field(default_factory=list)  # (reach position, line)

    def index_of(self, reach_id: int) -> int:
        """Position of a reach id, or -1."""
        pos = int(np.searchsorted(self.ids, reach_id))
        return pos if pos < len(self.ids) and self.ids[pos] == reach_id else -1


def write(reaches: Reaches) -> bytes:
    order = np.argsort(reaches.ids, kind="stable")
    ids = reaches.ids[order].astype(np.int64)
    if len(ids) > 1 and (np.diff(ids) <= 0).any():
        raise ValueError("duplicate reach ids")
    downstream = reaches.downstream[order].astype(np.int64)
    links = np.where(
        downstream == NO_DOWNSTREAM, 0, encode.zigzag(downstream - ids).astype(np.int64) + 1
    ).astype(np.uint64)
    origin = np.array(reaches.origin, dtype=np.int64)

    out = bytearray(MAGIC)
    out += struct.pack("<BBB", VERSION, reaches.kind, len(reaches.regions))
    out += struct.pack(f"<{len(reaches.regions)}H", *reaches.regions)
    out += struct.pack("<ii", *reaches.origin)
    out += encode.varints(np.array([len(ids)], dtype=np.uint64))
    out += encode.varints(np.diff(ids, prepend=0).astype(np.uint64))
    out += encode.varints(links)
    out += reaches.orders[order].astype(np.uint8).tobytes()
    out += encode.varints(reaches.lengths_m[order].astype(np.uint64))
    for position in order.tolist():
        out += encode.encode_line(reaches.lines[position] - origin)
    new_position = np.empty(len(order), dtype=np.int64)
    new_position[order] = np.arange(len(order))
    out += encode.varints(np.array([len(reaches.branches)], dtype=np.uint64))
    for parent, line in sorted(reaches.branches, key=lambda b: int(new_position[b[0]])):
        out += encode.varints(np.array([new_position[parent]], dtype=np.uint64))
        out += encode.encode_line(line - origin)
    return bytes(out)


def read(data: bytes) -> Reaches:
    if data[:4] != MAGIC:
        raise ValueError("not a Raindrop data file")
    version, kind, region_count = struct.unpack_from("<BBB", data, 4)
    if version != VERSION:
        raise ValueError(f"unsupported version {version}")
    pos = 7
    regions = list(struct.unpack_from(f"<{region_count}H", data, pos))
    pos += 2 * region_count
    origin = struct.unpack_from("<ii", data, pos)
    pos += 8
    (count,), pos = encode.read_varints(data, 1, pos)
    count = int(count)
    deltas, pos = encode.read_varints(data, count, pos)
    ids = np.cumsum(deltas.astype(np.int64))
    links, pos = encode.read_varints(data, count, pos)
    links = links.astype(np.int64)
    downstream = np.where(links == 0, NO_DOWNSTREAM, ids + encode.unzigzag(np.maximum(links - 1, 0)))
    orders = np.frombuffer(data, dtype=np.uint8, count=count, offset=pos)
    pos += count
    lengths, pos = encode.read_varints(data, count, pos)
    base = np.array(origin, dtype=np.int64)
    lines = []
    for _ in range(count):
        line, pos = encode.decode_line(data, pos)
        lines.append(line + base)
    (branch_count,), pos = encode.read_varints(data, 1, pos)
    branches = []
    for _ in range(int(branch_count)):
        (parent,), pos = encode.read_varints(data, 1, pos)
        line, pos = encode.decode_line(data, pos)
        branches.append((int(parent), line + base))
    if pos != len(data):
        raise ValueError("trailing bytes")
    return Reaches(kind, regions, origin, ids, downstream, orders, lengths.astype(np.int64), lines, branches)
