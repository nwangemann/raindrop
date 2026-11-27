# ADR 2: GEOGLOWS v2 as the river network; a pure-Python pipeline

Date: 2026-11-27. Status: accepted.

## Context

The app needs a global river network in which every reach names the reach downstream of it. The data is processed offline and published as static files, and this repository is public, so the licence must allow open redistribution of derived data.

## Decision

- **River network: GEOGLOWS v2 hydrography** (about 7 million reaches, derived from TDX-Hydro). GEOGLOWS is CC BY 4.0 and lists TDX-Hydro as CC BY-SA 4.0. Each reach carries its id (`LINKNO`), the downstream id (`DSLINKNO`), Strahler order, length and contributing area.
- **HydroRIVERS was rejected.** It is under a custom WWF licence that forbids stand-alone distribution, requires an equally protective end-user licence and record keeping, and can be terminated at will.
- **Derived data files are published under CC BY-SA 4.0** with attribution to GEOGLOWS and TDX-Hydro. The app's source code keeps its MIT licence.
- **Pipeline: Python with numpy only.** GeoPackage files are SQLite, so they are read with the standard library and a small WKB decoder. GDAL was not adopted: it is a heavy install for the two geometry types we need.

## Consequences

- Source downloads are large (0.1 to 1.7 GB per region, 125 regions). They stay out of the repository, in `pipeline/data/`.
- The network is derived from elevation data. It follows terrain, not engineering, so canals and reversed rivers are wrong in places.
- A reach whose downstream id is not in the same region file flows into another region; the global build must join regions.
