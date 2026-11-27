"""The binary file the app reads: a set of reaches with links and geometry.

Tiles and trunks share this layout (all integers little-endian; "varint" is
unsigned LEB128, "svarint" is zigzag then varint):

    magic        4 bytes  "RDRP"
    version      u8       6
    kind         u8       0 = tile, 1 = trunk
    regions      u8 n, then n * u16   source regions with reaches in this file
    origin       i32 lon, i32 lat     in units of 1e-5 degrees
    count        varint               number of reaches
    ids          count * varint       ascending; first absolute, then differences
    downstream   count * varint       0 = none, else zigzag(downstream id - id) + 1
    orders       count * u8           bits 0-3: Strahler order; bit 4: the reach runs through a lake;
                                      bits 5-6: how the journey ends, on a network's last reach
                                      (0 = not known, 1 = inland lake, 2 = ocean, 3 = dry basin);
                                      bit 7: that lake is a reservoir
    region index count * u8           position in `regions` of each reach's region;
                                      present only when the file has more than one region
    lengths      count * varint       metres
    names        varint k, then k * (varint byte length, UTF-8 text)
    name index   count * varint       0 = no name, else position in `names` + 1
    ending names one varint for each reach whose ending is not 0, in order: the name of where
                                      the journey ends (a sea), 0 = none, else position in `names` + 1
    geometry     count lines, each:   varint n, then n * (svarint dlon, svarint dlat)
                                      first point relative to origin, rest to the previous point
    branches     varint m, then m * (varint reach position, line as above)

Reaches are sorted by id so a reader can binary-search them. Every line runs
upstream to downstream. A branch is a headwater stream that flows into the
upstream end of the reach at the given position; it has no id of its own.

A reach in a lake carries the lake's name, not the river's. Names are ready
to show ("Missouri River", "Lake Powell").

A tile on the boundary between two source regions holds reaches of both. The
region index tells a reader which region's trunk continues a reach.
"""

from __future__ import annotations

import struct
from dataclasses import dataclass, field

import numpy as np

from . import encode

MAGIC = b"RDRP"
VERSION = 6
KIND_TILE = 0
KIND_TRUNK = 1
QUANTUM = 1e-5  # degrees per coordinate unit
NO_DOWNSTREAM = -1
NO_NAME = -1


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
    region_index: np.ndarray | None = None  # per reach, position in `regions`; None = all the first
    in_lake: np.ndarray | None = None  # bool per reach; None = none
    ending: np.ndarray | None = None  # uint8 per reach, 0-3; None = not known
    names: list[str] = field(default_factory=list)
    name_index: np.ndarray | None = None  # per reach, position in `names` or NO_NAME; None = none named
    reservoir: np.ndarray | None = None  # bool per reach: the lake it runs through is a reservoir
    ending_name_index: np.ndarray | None = None  # per reach, position in `names` of where the journey ends, or NO_NAME

    def __post_init__(self):
        if self.region_index is None:
            self.region_index = np.zeros(len(self.ids), dtype=np.uint8)
        if self.in_lake is None:
            self.in_lake = np.zeros(len(self.ids), dtype=bool)
        if self.ending is None:
            self.ending = np.zeros(len(self.ids), dtype=np.uint8)
        if self.name_index is None:
            self.name_index = np.full(len(self.ids), NO_NAME, dtype=np.int32)
        if self.reservoir is None:
            self.reservoir = np.zeros(len(self.ids), dtype=bool)
        if self.ending_name_index is None:
            self.ending_name_index = np.full(len(self.ids), NO_NAME, dtype=np.int32)

    def ending_name_of(self, position: int) -> str | None:
        at = int(self.ending_name_index[position])
        return None if at == NO_NAME else self.names[at]

    def name_of(self, position: int) -> str | None:
        at = int(self.name_index[position])
        return None if at == NO_NAME else self.names[at]

    def region_of(self, position: int) -> int:
        """The source region a reach belongs to."""
        return self.regions[int(self.region_index[position])]

    def index_of(self, reach_id: int) -> int:
        """Position of a reach id, or -1."""
        pos = int(np.searchsorted(self.ids, reach_id))
        return pos if pos < len(self.ids) and self.ids[pos] == reach_id else -1


def _compact_names(names: list[str], *indexes: np.ndarray) -> tuple[list[str], list[np.ndarray]]:
    """Drop unused names and repeats; the names come out sorted. Each index array is renumbered."""
    indexes = [np.asarray(index, dtype=np.int64) for index in indexes]
    used = sorted({names[i] for index in indexes for i in set(index[index != NO_NAME].tolist())})
    position = {name: at for at, name in enumerate(used)}
    lookup = np.array([position.get(name, NO_NAME) for name in names] + [NO_NAME], dtype=np.int32)
    return used, [lookup[index] for index in indexes]


def select(reaches: Reaches, keep: np.ndarray) -> Reaches:
    """The reaches where `keep` is true, with their branches. Regions left unused are dropped."""
    positions = np.flatnonzero(keep)
    new_position = np.full(len(reaches.ids), -1, dtype=np.int64)
    new_position[positions] = np.arange(len(positions))
    used = sorted(set(reaches.region_index[positions].tolist()))
    renumber = np.zeros(len(reaches.regions) + 1, dtype=np.uint8)
    renumber[used] = np.arange(len(used))
    names, (name_index, ending_name_index) = _compact_names(
        reaches.names, reaches.name_index[positions], reaches.ending_name_index[positions]
    )
    return Reaches(
        kind=reaches.kind,
        regions=[reaches.regions[i] for i in used],
        origin=reaches.origin,
        ids=reaches.ids[positions],
        downstream=reaches.downstream[positions],
        orders=reaches.orders[positions],
        lengths_m=reaches.lengths_m[positions],
        lines=[reaches.lines[i] for i in positions.tolist()],
        branches=[(int(new_position[p]), line) for p, line in reaches.branches if keep[p]],
        region_index=renumber[reaches.region_index[positions]],
        in_lake=reaches.in_lake[positions],
        ending=reaches.ending[positions],
        names=names,
        name_index=name_index,
        reservoir=reaches.reservoir[positions],
        ending_name_index=ending_name_index,
    )


def merge(first: Reaches, second: Reaches) -> Reaches:
    """Both files' reaches in one file. They must share kind and origin and have no id in common."""
    if first.kind != second.kind or tuple(first.origin) != tuple(second.origin):
        raise ValueError("files differ in kind or origin")
    regions = list(first.regions) + [r for r in second.regions if r not in first.regions]
    second_index = np.array([regions.index(r) for r in second.regions], dtype=np.uint8)[second.region_index]
    shift = len(first.ids)
    def shifted(index: np.ndarray) -> np.ndarray:
        return np.where(index == NO_NAME, NO_NAME, index.astype(np.int64) + len(first.names))

    names, (name_index, ending_name_index) = _compact_names(
        list(first.names) + list(second.names),
        np.concatenate([first.name_index.astype(np.int64), shifted(second.name_index)]),
        np.concatenate([first.ending_name_index.astype(np.int64), shifted(second.ending_name_index)]),
    )
    return Reaches(
        kind=first.kind,
        regions=regions,
        origin=first.origin,
        ids=np.concatenate([first.ids, second.ids]),
        downstream=np.concatenate([first.downstream, second.downstream]),
        orders=np.concatenate([first.orders, second.orders]),
        lengths_m=np.concatenate([first.lengths_m, second.lengths_m]),
        lines=list(first.lines) + list(second.lines),
        branches=list(first.branches) + [(p + shift, line) for p, line in second.branches],
        region_index=np.concatenate([first.region_index.astype(np.uint8), second_index]),
        in_lake=np.concatenate([first.in_lake, second.in_lake]),
        ending=np.concatenate([first.ending, second.ending]),
        names=names,
        name_index=name_index,
        reservoir=np.concatenate([first.reservoir, second.reservoir]),
        ending_name_index=ending_name_index,
    )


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
    orders = reaches.orders[order].astype(np.uint8)
    ending = reaches.ending[order].astype(np.uint8)
    if (len(orders) and int(orders.max()) > 15) or (len(ending) and int(ending.max()) > 3):
        raise ValueError("stream order or ending out of range")
    in_lake = reaches.in_lake[order].astype(np.uint8)
    reservoir = reaches.reservoir[order].astype(np.uint8) & in_lake
    out += (orders | (in_lake << 4) | (ending << 5) | (reservoir << 7)).tobytes()
    if len(reaches.regions) > 1:
        region_index = reaches.region_index[order].astype(np.uint8)
        if len(region_index) and int(region_index.max()) >= len(reaches.regions):
            raise ValueError("region index out of range")
        out += region_index.tobytes()
    out += encode.varints(reaches.lengths_m[order].astype(np.uint64))
    ending_names = np.where(ending != 0, reaches.ending_name_index[order], NO_NAME)
    names, (name_index, ending_names) = _compact_names(reaches.names, reaches.name_index[order], ending_names)
    out += encode.varints(np.array([len(names)], dtype=np.uint64))
    for name in names:
        text = name.encode("utf-8")
        out += encode.varints(np.array([len(text)], dtype=np.uint64)) + text
    out += encode.varints((name_index.astype(np.int64) + 1).astype(np.uint64))
    out += encode.varints((ending_names[ending != 0].astype(np.int64) + 1).astype(np.uint64))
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
    packed = np.frombuffer(data, dtype=np.uint8, count=count, offset=pos)
    orders, in_lake, ending, reservoir = packed & 0x0F, (packed & 0x10) != 0, (packed >> 5) & 0x03, (packed & 0x80) != 0
    pos += count
    region_index = None
    if region_count > 1:
        region_index = np.frombuffer(data, dtype=np.uint8, count=count, offset=pos)
        if count and int(region_index.max()) >= region_count:
            raise ValueError("region index out of range")
        pos += count
    lengths, pos = encode.read_varints(data, count, pos)
    (name_count,), pos = encode.read_varints(data, 1, pos)
    names = []
    for _ in range(int(name_count)):
        (size,), pos = encode.read_varints(data, 1, pos)
        names.append(data[pos : pos + int(size)].decode("utf-8"))
        pos += int(size)
    name_index, pos = encode.read_varints(data, count, pos)
    name_index = name_index.astype(np.int64).astype(np.int32) - 1
    with_ending = np.flatnonzero(ending != 0)
    ending_names, pos = encode.read_varints(data, len(with_ending), pos)
    ending_name_index = np.full(count, NO_NAME, dtype=np.int32)
    ending_name_index[with_ending] = ending_names.astype(np.int64).astype(np.int32) - 1
    if count and max(int(name_index.max()), int(ending_name_index.max())) >= len(names):
        raise ValueError("name index out of range")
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
    return Reaches(kind, regions, origin, ids, downstream, orders, lengths.astype(np.int64), lines, branches, region_index, in_lake, ending,
        names, name_index, reservoir, ending_name_index,
    )
