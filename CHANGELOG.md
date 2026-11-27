# Changelog

## Unreleased

- Project scaffold: SwiftUI app with splash screen and MapKit globe, tap to place a raindrop, Reset.
- `RaindropCore` package: coordinate, journey model and journey cursor, with tests.
- Data pipeline: GeoPackage reader, reach graph with snapping and downstream tracing, polyline encoder; golden journeys pass on the Mississippi basin.
- Decisions: GEOGLOWS v2 as the river network (ADR 2); tiles plus trunk data layout (ADR 3).
- Data pipeline: binary tile and trunk files with headwater branches, a reference tracer over them, and a one-region build.
- `RaindropCore`: data file decoder and river tracer, verified against the pipeline on real files.
- Data pipeline: golden journeys for the Colorado River and the Great Basin, including inland endings.
- Data files, format version 3: tiles on a region boundary hold the reaches of every region that touches them and record each reach's region; the tracers in the pipeline and in `RaindropCore` read only that region's trunk.
- Data pipeline: river names matched onto reaches from Natural Earth lines and GeoNames stream points (ADR 4), with shapefile and GeoNames readers; golden journeys check the sequence of rivers from eleven cities.
- Data files, format version 4: each reach records whether it runs through a lake, and a network that ends in an inland lake says so; `RaindropCore` exposes both on traced reaches.
