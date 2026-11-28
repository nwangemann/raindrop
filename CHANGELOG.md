# Changelog

## Unreleased

- A showcase page for the project (`docs/index.html`), published with GitHub Pages.
- The app can carry its river data: `scripts/pack-data.sh` packs the built files into one file that the next build bundles, so a demo needs no server (`ReachFilePack`).
- The journey's line is drawn a little coarser at river scale, so meanders no longer smear into a thick band.
- Dark and tinted variants of the app icon.
- A stage's length no longer counts the part of the first stream above the drop.
- A drop in a lake that is not in the data names the lake.
- A touch during the fall no longer leaves the camera waiting and then splashing in the wrong place; it goes straight to the first stage.

## 0.1.0 — 2026-11-27

The first complete version of the app, for two river regions and the iOS Simulator. Not hosted, and not yet run on a device.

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
- Data files, format version 5: river and lake names are stored with the reaches, ready to show, and a lake can be marked as a reservoir. Lakes are named from GeoNames points inside their outlines.
- `RaindropCore`: a traced path becomes a journey of stages, one per river or lake, with descriptions for water that has no name ("A tributary of the Colorado River").
- Data pipeline: lakes are named from Natural Earth's lake outlines first, then GeoNames points; every network's end is marked as the sea, an inland lake or a dry basin, using Natural Earth's coastline. A journey now knows that it reaches the sea.
- Data files, format version 6: a network that reaches the sea records the sea's name, from Natural Earth's marine areas; a journey from Denver ends in the Gulf of Mexico, one from Aspen in the Gulf of California.
- App: a tap now loads the journey. River data files are fetched over HTTP and cached on disk (`CachedReachFileSource`); the bottom card shows a spinner while they download, then where the journey ends, or a failure with a retry. `scripts/serve-data.sh` serves the pipeline's output to the simulator until the data is hosted.
- App: the journey is drawn on the map from the drop to a marker at its end, and the camera flies to show all of it. `JourneyLine` in `RaindropCore` holds the line, its bounds and simplified copies for wider views.
- App: Restart (back to the first stage) and Reset (back to the globe) are always on the stage card, and each can be taken back with Undo for six seconds.
- UI tests: a test target drives a drop near Denver through every stage, the directions, Restart, Reset and Undo in the simulator (`scripts/ui-test.sh`); `scripts/check.sh` builds them.
- App: the splash now leaves when the map has drawn rather than on a timer, never sooner than 0.6 s or later than 4 s (`SplashGate` in `RaindropCore`).
- App: edge cases have their own words. A tap that misses the Earth says so; a drop in the sea is "Already at sea" with the sea's name; land without data is "No rivers mapped here yet".
- App: an about screen with what to keep in mind and credits for GEOGLOWS, GeoNames, Natural Earth and Apple Maps. Accessibility: a VoiceOver action to drop in the middle of the map, Reduce Motion honoured throughout, and a stage card that holds together at the largest text sizes.
- Performance: budgets measured in the simulator and recorded in `docs/performance.md`. Launch, journey loading and app size are within budget; memory over a long journey is not yet.
- Performance: the memory over budget is the map's own imagery cache, which levels off after two journeys; the budget is restated as no growth between journeys. Debug builds can run a scripted tour for measuring.
- App: one designed look. Always dark, night-tinted glass cards, a water blue for the journey and a sea green for its end, rounded type, icon tiles and three button styles (`docs/design.md`).
- App: an icon — a raindrop falling to the Earth at night and the river it becomes — drawn in code by `scripts/make-icon.swift`; the splash shows the same drop.
- README: a demo recording and screenshots of the main screens (`docs/media/`).
- Docs: the README and the other documents brought in line with the app as it is: what works, what is missing, known limits, and how to build the data.
