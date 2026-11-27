# Architecture

Raindrop has three parts. Only the first two exist in any form today; this page marks what is built and what is planned.

## 1. App (`Raindrop/`) — scaffolded

SwiftUI, MapKit, Swift 6 language mode. No third-party dependencies.

- `RaindropApp` → `RootView`: shows `SplashView` over the globe, then fades it out. The system launch screen uses the same background colour, so there is no flash between launch, splash and globe.
- `GlobeView`: a MapKit globe. A tap is converted to a coordinate and marked as the raindrop. Reset clears it and returns the camera home.

The Xcode project uses a file-system-synchronized group for `Raindrop/`, so new source files are picked up without editing the project file.

## 2. Core (`RaindropCore/`) — started

A local Swift package holding everything that is not UI. It imports neither SwiftUI nor MapKit, so it is tested on the host with `swift test`, without a simulator.

- `Coordinate`: a WGS 84 point with validation and display formatting.
- `Journey`, `Stage`, `WaterBodyKind`, `Terminus`: the model of a raindrop's path. A journey ends at an ocean or in an inland basin with no outlet.
- `Journey.init(origin:landing:path:)` (`JourneyBuilder.swift`): turns a traced path into stages, one per water body. Reaches are grouped by name and by lake. A stretch without a name directly below a named river is still that river while the stream order has not risen; pieces of one named lake join across short gaps, and a sliver of lake without a name joins the named lake it touches. A stage that still has no name gets a description from what it leads to ("A tributary of the Colorado River", "A lake on the Ohio River"). A stage is a river or a stream by the words in its name, else by stream order. The journey starts with an overland stage when the drop lands more than 50 m from a stream. It ends at the sea, in a named inland lake or in a dry basin, as the data files say; the sea is not named yet.
- `JourneyCursor`: the position within a journey (next, previous, restart). Stepping past either end does nothing.

- `ReachFile`: decodes a tile or trunk file, including each reach's name and lake flags.
- `RiverTracer`: finds the stream nearest a point and follows it downstream, asking a `ReachFileSource` for files as needed. Tested against real files built by the pipeline: the Denver journey matches the pipeline's reference tracer reach for reach and reads one tile and one trunk.

Stages are tested on two real journeys (Denver to the Mississippi's mouth in five rivers; Aspen down the Colorado through Lakes Powell, Mead, Mohave and Havasu) and on small made-up paths.

Planned here: naming the sea a journey ends in.

## 3. Data pipeline (`pipeline/`) and hosting — started

Python with numpy only. So far: a GeoPackage reader (`gpkg.py`), the reach graph with snapping and downstream tracing (`network.py`), and polyline simplification and compact encoding (`encode.py`). Tracing is verified on the Mississippi region against known journeys (for example Denver to the Gulf of Mexico: 864 reaches, 4,153 km).

The published layout is one-degree tiles for the reaches near a point plus one trunk file of large rivers per region; see [ADR 3](adr/0003-data-file-layout.md). The writers and a reference tracer that reads only the published files are in `container.py` and `tiles.py`; `build_region.py` builds one region into a folder shared by all regions, merging the tiles on a region boundary; such a tile records each reach's region so the tracer knows which trunk continues it. Reaches that run through a lake, and networks that end in one, are found from the region's lakes file (`lakes.py`) and stored with each reach. River names are matched onto reaches from Natural Earth lines and GeoNames points (`names.py`, with readers in `shapefile.py` and `geonames.py`; `build_names.py` reports coverage for a region; see [ADR 4](adr/0004-river-names.md)); they are not written into the data files yet. The global build and hosting are not built yet. Sources are in [data-sources.md](data-sources.md).

## Rules

- Logic goes in `RaindropCore` with tests; views stay thin.
- No dependency is added without an ADR in `docs/adr/`.
