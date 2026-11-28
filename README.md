# Raindrop

Tap any point on Earth and follow a raindrop from where it lands to where it ends: the streams, tributaries, rivers and lakes it passes through on the way to the ocean.

**[See the showcase page](https://nwangemann.github.io/raindrop/)**

<p align="center">
  <img src="docs/media/demo.gif" width="300" alt="A raindrop is dropped on Denver: the camera falls from space to the spot, then follows the water stage by stage down the South Platte, Platte, Missouri and Mississippi to the Gulf of Mexico.">
</p>

| The globe | The landing | A river stage | The whole way | As directions |
| --- | --- | --- | --- | --- |
| ![The Earth at night with the hint to tap anywhere](docs/media/globe.jpg) | ![The drop has landed in Denver; the card shows the first stage](docs/media/landing.jpg) | ![The South Platte River highlighted on the map](docs/media/river-stage.jpg) | ![The Mississippi stage, ending in the Gulf of Mexico](docs/media/journey-end.jpg) | ![The journey as a list of rivers joined, with distances](docs/media/directions.jpg) |

Recorded in the iOS Simulator, with the river data served from the same machine.

An educational iOS app for curious adults.

- **Tap anywhere on the globe.** The tap is corrected so the drop lands under your finger, even at the edge of the Earth.
- **Fall with the drop.** The camera dives from wherever you are to the spot where it lands, while the river data for that spot loads.
- **Follow the water.** A card walks through the journey stage by stage (each stream, river, lake and reservoir by name, with its length), with Next and Previous or a swipe; the camera flies to each stage and the line shows how far along you are.
- **Read it as directions.** "Joins the Missouri River after 1,146 km". Tapping a line jumps to that stage.
- **Endings and edges have their own words.** The sea by name, a lake with no outlet, a drop that is already at sea, land that is not mapped yet, a tap that missed the Earth.
- **Start over.** Restart goes back to the first stage and Reset returns to the globe; either can be taken back with Undo for a few seconds.

## Status

A working demo, not a release. Everything above works in the iOS Simulator and is covered by unit tests, data tests and UI tests.

What is not there yet:

- **The whole world.** River data is built for two regions: the Mississippi basin, and the Colorado River with the Great Basin. Elsewhere the app says the rivers are not mapped yet.
- **Hosting.** Nothing is online. The data files are served from your own machine during development, or packed into the app for a demo that needs no server.
- **A real phone.** Nothing has been run or measured on a device, and VoiceOver has not been tried by ear.

Known limits: the first stretch from the drop to the nearest stream is a straight line; canals, dams and diversions are not in the river model; many small streams have no name and are described by the water they lead to; a tap at the very edge of the globe may be refused.

## How it works

1. An offline data pipeline turns a global river network into small tiles plus a trunk file of large rivers per region. Every river segment knows the segment it flows into.
2. Those files are served as static assets. There is no backend.
3. The app finds the segment nearest the tapped point and follows the chain downstream, grouping segments into named stages.

4. Everything the app needs to decide (tracing, stages, wording, timing of the fall) lives in a package that is tested without a simulator.

See [docs/architecture.md](docs/architecture.md), [docs/data-sources.md](docs/data-sources.md), [docs/design.md](docs/design.md), [docs/performance.md](docs/performance.md) and the decisions in [docs/adr/](docs/adr/). How it was built is in [docs/ai-workflow.md](docs/ai-workflow.md); what changed is in [CHANGELOG.md](CHANGELOG.md).

## Requirements

- Xcode 16 or later (built with Xcode 27.2, Swift 6)
- iOS 18 or later

No third-party dependencies.

## Run

The river data is not hosted yet, so build one region first. This needs Python 3.9 or later and about 2 GB of disk; the download runs at about 1 MB a second.

```sh
python3 -m venv pipeline/.venv
pipeline/.venv/bin/pip install -r pipeline/requirements.txt
mkdir -p pipeline/data/geoglows
curl -o pipeline/data/geoglows/streams_714.gpkg \
  "https://geoglows-v2.s3.us-west-2.amazonaws.com/hydrography/vpu=714/streams_714.gpkg"
cd pipeline && .venv/bin/python build_region.py data/geoglows/streams_714.gpkg 714 out && cd ..
```

That builds the Mississippi basin (region 714) without names or lakes. Lakes are marked when `lakes_714.gpkg` from the same folder of the bucket is beside the streams file. River, lake and sea names are added when the Natural Earth and GeoNames files listed in [docs/data-sources.md](docs/data-sources.md) are in `pipeline/data/`. Then serve the data to the simulator:

```sh
./scripts/serve-data.sh
```

Open `Raindrop.xcodeproj` in Xcode and run the `Raindrop` scheme on a simulator. Without the server the app still runs and says that it cannot reach the river data. To use another address, set `RaindropDataURL` in `Config/Info.plist` or the `RAINDROP_DATA_URL` environment variable in the scheme.

### Without a server

```sh
./scripts/pack-data.sh
```

packs everything in `pipeline/out/` into one file, `Raindrop/rivers.pack` (23 MB for the two regions built so far). The next build of the app carries it and reads its river data from there: no server, no network for the rivers. Places the pack does not cover read as not mapped. The pack is not checked in; delete it to go back to fetching, or set `RAINDROP_DATA_URL` for one run.

## Check

```sh
./scripts/check.sh
```

Runs the `RaindropCore` unit tests on the host (and the pipeline tests when its environment exists), then builds the app and its UI tests for the iOS Simulator.

```sh
./scripts/ui-test.sh
```

Runs the UI tests in a simulator (iPhone 17 Pro unless you pass another name or id): a drop near Denver, every stage forward and back, the directions, Restart, Reset and Undo. They follow a real journey, so they need the river data for the Mississippi region: packed into the app, or in `pipeline/out/`, where the script starts the data server if it is not running. About a minute and a half.

## Layout

| Path | What |
|---|---|
| `Raindrop/` | The SwiftUI app (views, assets) |
| `RaindropUITests/` | UI tests that drive the app in the simulator |
| `RaindropCore/` | Swift package with the pure logic and its tests; no UI imports |
| `pipeline/` | Offline Python tools that turn source river data into the app's data files |
| `Config/` | Info.plist additions (launch screen) |
| `scripts/` | Local checks and the development data server |
| `docs/` | Architecture, decisions, data sources, [design](docs/design.md), [performance](docs/performance.md) |

## Licence

MIT. See [LICENSE](LICENSE). Data sources carry their own licences; see [docs/data-sources.md](docs/data-sources.md).
