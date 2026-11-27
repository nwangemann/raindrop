"""Compact polyline encoding: simplify, quantize, delta, zigzag, varint."""

from __future__ import annotations

import numpy as np


def simplify(points: np.ndarray, tolerance: float) -> np.ndarray:
    """Douglas-Peucker simplification. `points` is (n, 2); endpoints are kept."""
    n = len(points)
    if n <= 2 or tolerance <= 0:
        return points
    pts = points.astype(np.float64)
    keep = np.zeros(n, dtype=bool)
    keep[0] = keep[-1] = True
    stack = [(0, n - 1)]
    while stack:
        first, last = stack.pop()
        if last - first < 2:
            continue
        a, b = pts[first], pts[last]
        seg = b - a
        inner = pts[first + 1 : last] - a
        norm = np.hypot(seg[0], seg[1])
        if norm == 0:
            dist = np.hypot(inner[:, 0], inner[:, 1])
        else:
            dist = np.abs(seg[0] * inner[:, 1] - seg[1] * inner[:, 0]) / norm
        worst = int(np.argmax(dist))
        if dist[worst] > tolerance:
            mid = first + 1 + worst
            keep[mid] = True
            stack.append((first, mid))
            stack.append((mid, last))
    return points[keep]


def zigzag(values: np.ndarray) -> np.ndarray:
    v = values.astype(np.int64)
    return ((v << 1) ^ (v >> 63)).astype(np.uint64)


def unzigzag(values: np.ndarray) -> np.ndarray:
    v = values.astype(np.uint64)
    return (v >> np.uint64(1)).astype(np.int64) ^ -(v & np.uint64(1)).astype(np.int64)


def varints(values: np.ndarray) -> bytes:
    """Encode unsigned integers as LEB128 varints."""
    out = bytearray()
    for value in values.tolist():
        while value >= 0x80:
            out.append((value & 0x7F) | 0x80)
            value >>= 7
        out.append(value)
    return bytes(out)


def read_varints(data: bytes, count: int, pos: int = 0) -> tuple[np.ndarray, int]:
    out = np.empty(count, dtype=np.uint64)
    for i in range(count):
        shift = value = 0
        while True:
            byte = data[pos]
            pos += 1
            value |= (byte & 0x7F) << shift
            if byte < 0x80:
                break
            shift += 7
        out[i] = value
    return out, pos


def encode_line(points: np.ndarray) -> bytes:
    """Encode integer (n, 2) points: vertex count, first point, then deltas."""
    flat = points.astype(np.int64)
    deltas = np.diff(flat, axis=0, prepend=np.zeros((1, 2), dtype=np.int64))
    return varints(np.array([len(flat)], dtype=np.uint64)) + varints(zigzag(deltas.reshape(-1)))


def decode_line(data: bytes, pos: int = 0) -> tuple[np.ndarray, int]:
    (count,), pos = read_varints(data, 1, pos)
    raw, pos = read_varints(data, int(count) * 2, pos)
    return np.cumsum(unzigzag(raw).reshape(-1, 2), axis=0), pos
