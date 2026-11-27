"""Measure encoded sizes for a region at several simplification tolerances.

Usage: python measure.py data/geoglows/streams_714.gpkg
"""

import sys
import zlib

import numpy as np

from raindrop_pipeline import encode
from raindrop_pipeline.network import COORD_SCALE, load_cached

QUANTUM = 1e-5  # degrees per unit in the encoded files (about 1 m)
SAMPLES = {
    "Denver": (-104.9903, 39.7392),
    "Billings": (-108.50, 45.78),
    "Pittsburgh": (-80.01, 40.44),
}


def encoded_reach(net, index: int, tolerance_deg: float) -> tuple[bytes, int]:
    pts = net.coords[net.offsets[index] : net.offsets[index + 1]]
    quantized = np.round(pts / (COORD_SCALE * QUANTUM)).astype(np.int64)
    simple = encode.simplify(quantized, tolerance_deg / QUANTUM)
    return encode.encode_line(simple), len(simple)


def main(path: str) -> None:
    net = load_cached(path)
    print(f"reaches {len(net)}, source vertices {len(net.coords)}")
    for tolerance_m in (30, 60, 120, 250):
        tolerance_deg = tolerance_m / 111195.0
        blobs, counts = zip(*(encoded_reach(net, i, tolerance_deg) for i in range(len(net))))
        sizes = np.array([len(b) for b in blobs])
        counts = np.array(counts)
        print(f"\ntolerance {tolerance_m} m: vertices {counts.sum()}, geometry {sizes.sum() / 1e6:.2f} MB")
        for low in (2, 4, 5, 6, 7):
            keep = net.order >= low
            raw = b"".join(b for b, k in zip(blobs, keep) if k)
            print(
                f"  order >= {low}: {int(keep.sum())} reaches, {len(raw) / 1e6:.2f} MB raw, "
                f"{len(zlib.compress(raw, 9)) / 1e6:.2f} MB deflated"
            )
        for name, (lon, lat) in SAMPLES.items():
            reach, _ = net.nearest_reach(lon, lat)
            trace = net.trace(reach)
            raw = b"".join(blobs[i] for i in trace)
            print(
                f"  journey {name}: {len(trace)} reaches, {int(counts[trace].sum())} vertices, "
                f"{len(raw) / 1e3:.0f} KB raw, {len(zlib.compress(raw, 9)) / 1e3:.0f} KB deflated"
            )
        # One-degree tiles: bytes of every reach that starts in the tile.
        starts = net.coords[net.offsets[:-1]] / COORD_SCALE
        tile = np.floor(starts[:, 0]).astype(int) * 1000 + np.floor(starts[:, 1]).astype(int)
        per_tile = np.bincount(np.unique(tile, return_inverse=True)[1], weights=sizes)
        print(
            f"  1-degree tiles: {len(per_tile)}, median {np.median(per_tile) / 1e3:.0f} KB, "
            f"max {per_tile.max() / 1e3:.0f} KB (raw, all orders)"
        )


if __name__ == "__main__":
    main(sys.argv[1])
