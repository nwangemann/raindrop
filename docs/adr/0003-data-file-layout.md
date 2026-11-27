# ADR 3: One-degree tiles plus a per-region trunk file

Date: 2026-11-27. Status: accepted and implemented in the pipeline (`container.py`, `tiles.py`).

## Context

A journey needs two things: the reaches near the tapped point, to find where the drop lands, and the chain of reaches from there to the sea. Shipping a whole river basin for that is wasteful: the Mississippi region alone is 223,906 reaches and 91 million source vertices (1.66 GB as downloaded).

Measured on that region (`pipeline/measure.py`), with coordinates quantized to 0.00001 degrees and polylines stored as delta-encoded varints:

| Simplification tolerance | Vertices kept | All reaches | Order 6 and above | Median / largest 1° tile | Denver → Gulf journey |
|---|---|---|---|---|---|
| 30 m | 6.4 M | 22.7 MB | 0.59 MB | 60 / 88 KB | 38 KB |
| 60 m | 3.6 M | 14.5 MB | 0.43 MB | 39 / 56 KB | 27 KB |
| 120 m | 2.1 M | 9.2 MB | 0.33 MB | 25 / 35 KB | 21 KB |
| 250 m | 1.2 M | 5.9 MB | 0.26 MB | 16 / 22 KB | 16 KB |

The table was measured before headwater streams were separated from main channels, so treat it as a comparison between tolerances; the built-file sizes below are the accurate ones. Sizes are geometry only, before general-purpose compression, which removes a further 15 to 25 percent. Reach counts fall by roughly half with each stream order: 13,687 of the region's reaches (6 percent) are order 6 or above.

## Decision

- **Simplify to 60 m** (Douglas-Peucker) and quantize to 0.00001 degrees (about 1 m).
- **Tiles:** one file per one-degree cell holding every reach that passes through it: id, downstream id, order, length, geometry. A reach crossing a cell edge is stored in each cell it touches. The tile for a point is found by rounding its coordinates down, so no index is needed beyond a small list of which tiles exist.
- **Headwater branches:** the smallest reaches in the source carry the two or three headwater streams that meet at their upstream end. These are stored with the reach as branches, without ids of their own, so a drop can land on one and the journey starts along it.
- **Trunk:** one file per source region holding all reaches of order 6 and above. It is fetched once and cached.
- **Tracing on the device:** snap to the nearest reach or branch in the tile, follow downstream links within the tile, and continue in the trunk once the chain reaches order 6. If a chain leaves the tile first, look in the trunk, then in the tile where the last reach ended.
- **One container format** for both kinds of file, documented at the top of `pipeline/raindrop_pipeline/container.py`: a short header, then columns (ids, downstream links, orders, lengths) and geometry, all as variable-length integers. Lines run upstream to downstream.

## Result on the Mississippi region

Built files: 424 tiles totalling 17.2 MB (median 46 KB, largest 66 KB) and a 510 KB trunk of 13,687 reaches. The build takes about a minute.

A reference tracer that reads only these files reproduces the source network's chain of reaches exactly for the five golden journeys. Each needed one tile and the trunk (two tiles when the start is near a tile edge): about 550 to 600 KB for a first journey, about 45 KB for later ones in the same region. On 200 random points, snapping against the tiles picks the same reach as snapping against the full-resolution source more than 90 percent of the time; the rest are near-ties moved by simplification.

## Consequences

- A first tap costs one tile plus the region's trunk. Later taps in the same region cost one tile.
- By scaling from this region (3.2 percent of the global reach count), the whole world is roughly 540 MB of tiles in about 13,000 files and 16 MB of trunks. These are estimates until the global build runs.
- Tiles on the boundary between two regions hold reaches from both. Each region's build merges its reaches into the tile and leaves the other regions' in place, and such a tile records the region of every reach (one byte each, only in tiles with more than one region), so a reader fetches only the trunk of the region the journey is in. Checked on the 13 tiles the two built regions share, along the Continental Divide.
- Each reach also records whether it runs through a lake and, on the last reach of a network, how the journey ends: in an inland lake, at the sea (the network ends within 10 km of Natural Earth's coastline) or in a dry basin (anywhere else). In the two regions built, river mouths lie within 5 km of the drawn coast and inland ends more than 10 km from it. A network that ends in a lake within 10 km of the coast counts as reaching the sea. A network that reaches the sea also records the sea's name (format version 6, one small number per network end): the Natural Earth marine area at the river mouth, or the first one met in rings of 5, 15 and 30 km around it. Every river mouth in the two regions built got one: Gulf of Mexico, Gulf of California or Pacific Ocean. Both fit in spare bits of the stream-order byte, so they add nothing to the file size. One more bit says that the lake is a reservoir.
- Names travel in the same files (format version 5): each file has a table of the names it uses and one index per reach. No extra request is needed to name a journey. This adds about 3% (tiles for the Mississippi region grow from 17.2 MB to 17.8 MB, the trunk from 510 KB to 530 KB). Names are stored ready to show, so the app does no name clean-up.
- In the two regions built so far, no reach flows into another region. If some regions do, the trunk must record where its exits lead.
- A low-order stream can cross a tile edge before it joins a large river, which costs an extra tile or two (Salt Lake City needed three tiles and the trunk).
- Simplification at 60 m is invisible at the zoom levels a journey is viewed at, but the path will not hug a meander when zoomed far in.
