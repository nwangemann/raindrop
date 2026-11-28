# Architecture

Raindrop has three parts. This page marks what is built and what is planned.

## 1. App (`Raindrop/`) — started

SwiftUI, MapKit, Swift 6 language mode. No third-party dependencies.

- `RaindropApp` → `RootView`: shows `SplashView` over the globe, then fades it out. The system launch screen uses the same background colour, so there is no flash between launch, splash and globe.
- `GlobeView`: a MapKit globe. A tap is resolved to the coordinate under the finger by a `TapResolver`, marked as the raindrop and handed to a `JourneyModel`. The camera then falls with the drop: from wherever it is, at whatever zoom, it glides over the drop and dives to 4 km above it (a `Fall` from the core drives a MapKit keyframe animation), a `LandingRipple` plays where it lands, and the camera pulls back. The river data loads during the fall. A loaded journey is drawn as a line with a marker where it ends, and the camera flies to where the whole path is in view. With Reduce Motion on there is no fall; the camera moves straight to the path. Taps are ignored during the fall and Reset cancels it. Known limits: in the simulator the map shows blank ground for about a second late in a fall from the whole globe, before its imagery arrives; a fall across the 180th meridian goes the long way round. When the camera stops, the view picks the copy of the line that suits what is in view. Reset clears everything and returns the camera home.
- `TapResolver`, `TapMark`: on the globe MapKit's screen-to-coordinate conversion acts as if the map were flat. It is exact in the middle of the screen and was measured up to 47 points out at the home zoom (about 12 at a camera distance of 12,000 km, 6 at 5,000 km, 2 at 1,500 km). What MapKit draws is right, so the resolver keeps an invisible annotation on the map, moves it to a candidate coordinate, reads where it is drawn and corrects, using `TapRefinement` from the core. Measured in the simulator: the mark ends within half a point of the tap in 2 to 5 corrections, under 0.3 s. A tap on the sky does nothing. Known limit: a tap within a few points of the globe's edge, or beyond a pole as seen from the camera, may also do nothing. In debug builds, launching with `-tapProbeDistance <metres>` shows a readout of the remaining offset for each tap.
- `JourneyPanel`: the card at the bottom, one layout per load state: the hint, a spinner while files download, a one-line summary of the journey, or a failure with what to do about it. No wait is blank.
- `DataConfig`: where the data comes from. The address is the `RaindropDataURL` key in `Config/Info.plist`, or the `RAINDROP_DATA_URL` environment variable when set. Until the data is hosted it points at `http://localhost:8717/`, which `scripts/serve-data.sh` serves from `pipeline/out/`; the app allows plain HTTP for local addresses only (`NSAllowsLocalNetworking`).

The Xcode project uses a file-system-synchronized group for `Raindrop/`, so new source files are picked up without editing the project file.

## 2. Core (`RaindropCore/`) — started

A local Swift package holding everything that is not UI. It imports neither SwiftUI nor MapKit, so it is tested on the host with `swift test`, without a simulator.

- `Coordinate`: a WGS 84 point with validation and display formatting.
- `Journey`, `Stage`, `WaterBodyKind`, `Terminus`: the model of a raindrop's path. A journey ends at an ocean or in an inland basin with no outlet.
- `Journey.init(origin:landing:path:)` (`JourneyBuilder.swift`): turns a traced path into stages, one per water body. Reaches are grouped by name and by lake. A stretch without a name directly below a named river is still that river while the stream order has not risen; pieces of one named lake join across short gaps, and a sliver of lake without a name joins the named lake it touches. A stage that still has no name gets a description from what it leads to ("A tributary of the Colorado River", "A lake on the Ohio River"). A stage is a river or a stream by the words in its name, else by stream order. The journey starts with an overland stage when the drop lands more than 50 m from a stream. It ends at a named sea, in a named inland lake or in a dry basin, as the data files say.
- `JourneyCursor`: the position within a journey (next, previous, restart). Stepping past either end does nothing.

- `ReachFile`: decodes a tile or trunk file, including each reach's name and lake flags.
- `RiverTracer`: finds the stream nearest a point and follows it downstream, asking a `ReachFileSource` for files as needed. Tested against real files built by the pipeline: the Denver journey matches the pipeline's reference tracer reach for reach and reads one tile and one trunk.

- `CachedReachFileSource` (`ReachFileStore.swift`): the `ReachFileSource` the app uses. It looks in memory, then in a cache folder on disk, then asks a `ReachFileFetcher` (`HTTPReachFileFetcher` for a static file server) and fills both. Cached files live under `Caches/river-data/v<format version>/` with the server's paths; folders of other format versions are deleted. Bytes that do not decode are never cached, and a cached file that no longer decodes is fetched again. Two requests for one file share one download. A tile the server does not have is "no data here", remembered for the run; a failed download is not remembered, so retrying works.
- `JourneyModel`, `JourneyLoadState`, `JourneyFailure` (`JourneyModel.swift`): an observable model that lands and traces a drop off the main actor and publishes idle, loading, loaded or failed. A later drop always wins over an earlier slow one. Failures are sorted into four kinds with their own wording: the data cannot be reached, the server did not send it, there are no rivers at the point, or the data cannot be read.
- `TapRefinement`, `ScreenPoint`: the arithmetic behind the tap correction. Given where the mark for the current aim was drawn, it returns the next aim, accept or reject. It learns how the mark follows the aim as it goes (Broyden's method in two dimensions), since near the globe's edge that differs by direction. Tested against a model of the globe built from the measured numbers.
- `Fall`: the timing of the camera's dive to the drop, planned on the logarithm of the camera distance so the zoom feels even: a slow start, a soft landing, 0.9 to 4 s depending on how far there is to fall. A camera already below the landing height does not climb.
- `JourneyLine`: the traced path as one line for the map, with its bounds and coarser copies (Douglas–Peucker at 0.2, 1, 5 and 25 km). `points(forVisibleKm:)` gives the coarsest copy whose error is under about a third of a screen point for what is in view. It is built with the journey, off the main actor. A path that crosses the 180th meridian is not handled yet.

Known limit: a cached file is trusted for as long as the format version stands. Data rebuilt under the same version is not picked up until the app's cache is cleared (delete the app in the simulator).

Stages are tested on two real journeys (Denver to the Mississippi's mouth in five rivers; Aspen down the Colorado through Lakes Powell, Mead, Mohave and Havasu) and on small made-up paths.

## 3. Data pipeline (`pipeline/`) and hosting — started

Python with numpy only. So far: a GeoPackage reader (`gpkg.py`), the reach graph with snapping and downstream tracing (`network.py`), and polyline simplification and compact encoding (`encode.py`). Tracing is verified on the Mississippi region against known journeys (for example Denver to the Gulf of Mexico: 864 reaches, 4,153 km).

The published layout is one-degree tiles for the reaches near a point plus one trunk file of large rivers per region; see [ADR 3](adr/0003-data-file-layout.md). The writers and a reference tracer that reads only the published files are in `container.py` and `tiles.py`; `build_region.py` builds one region into a folder shared by all regions, merging the tiles on a region boundary; such a tile records each reach's region so the tracer knows which trunk continues it. Reaches that run through a lake, and networks that end in one, are found from the region's lakes file (`lakes.py`) and stored with each reach. River names are matched onto reaches from Natural Earth lines and GeoNames points (`names.py`, with readers in `shapefile.py` and `geonames.py`; `build_names.py` reports coverage for a region; see [ADR 4](adr/0004-river-names.md)); they are not written into the data files yet. The global build and hosting are not built yet; for development the app reads the files from a local static server (`scripts/serve-data.sh`). Sources are in [data-sources.md](data-sources.md).

## Rules

- Logic goes in `RaindropCore` with tests; views stay thin.
- No dependency is added without an ADR in `docs/adr/`.
