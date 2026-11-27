# ADR 3: One-degree tiles plus a per-region trunk file

Date: 2026-11-27. Status: accepted (layout); byte-level format still to be specified.

## Context

A journey needs two things: the reaches near the tapped point, to find where the drop lands, and the chain of reaches from there to the sea. Shipping a whole river basin for that is wasteful: the Mississippi region alone is 223,906 reaches and 91 million source vertices (1.66 GB as downloaded).

Measured on that region (`pipeline/measure.py`), with coordinates quantized to 0.00001 degrees and polylines stored as delta-encoded varints:

| Simplification tolerance | Vertices kept | All reaches | Order 6 and above | Median / largest 1° tile | Denver → Gulf journey |
|---|---|---|---|---|---|
| 30 m | 6.4 M | 22.7 MB | 0.59 MB | 60 / 88 KB | 38 KB |
| 60 m | 3.6 M | 14.5 MB | 0.43 MB | 39 / 56 KB | 27 KB |
| 120 m | 2.1 M | 9.2 MB | 0.33 MB | 25 / 35 KB | 21 KB |
| 250 m | 1.2 M | 5.9 MB | 0.26 MB | 16 / 22 KB | 16 KB |

Sizes are geometry only, before general-purpose compression, which removes a further 15 to 25 percent. Reach counts fall by roughly half with each stream order: 13,687 of the region's reaches (6 percent) are order 6 or above.

## Decision

- **Simplify to 60 m** (Douglas-Peucker) and quantize to 0.00001 degrees (about 1 m).
- **Tiles:** one file per one-degree cell holding every reach that starts in it: id, downstream id, order, length, geometry. The tile for a point is found by rounding its coordinates down, so no index is needed beyond a small list of which tiles exist.
- **Trunk:** one file per source region holding all reaches of order 6 and above. It is fetched once and cached.
- **Tracing on the device:** snap to the nearest reach in the tile, follow downstream links within the tile, and continue in the trunk once the chain reaches order 6. If a low-order chain leaves the tile first, fetch the neighbouring tile.

## Consequences

- A first tap costs about one tile (around 45 KB with attributes) plus the region's trunk (under 0.5 MB for the largest North American region). Later taps in the same region cost one tile.
- By scaling from this region (3.2 percent of the global reach count), the whole world is roughly 450 MB of tiles in about 13,000 files and 13 MB of trunks. These are estimates until the global build runs.
- Journeys that cross a source-region boundary need the next region's trunk; the trunk must record where its exits lead.
- Simplification at 60 m is invisible at the zoom levels a journey is viewed at, but the path will not hug a meander when zoomed far in.
