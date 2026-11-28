# Raindrop

Tap any point on Earth and follow a raindrop from where it lands to where it ends: the streams, tributaries, rivers and lakes it passes through on the way to the ocean.

<p align="center">
  <img src="docs/media/demo.gif" width="300" alt="A raindrop is dropped on Denver: the camera falls from space to the spot, then follows the water stage by stage down the South Platte, Platte, Missouri and Mississippi to the Gulf of Mexico.">
</p>

| The globe | The landing | A river stage | The whole way | As directions |
| --- | --- | --- | --- | --- |
| ![The Earth at night with the hint to tap anywhere](docs/media/globe.jpg) | ![The drop has landed in Denver; the card shows the first stage](docs/media/landing.jpg) | ![The South Platte River highlighted on the map](docs/media/river-stage.jpg) | ![The Mississippi stage, ending in the Gulf of Mexico](docs/media/journey-end.jpg) | ![The journey as a list of rivers joined, with distances](docs/media/directions.jpg) |

Recorded in the iOS Simulator, with the river data served from the same machine.

An educational iOS app for curious adults. Status: **early**. Tap the globe and you fall with the raindrop to the spot where it lands, while the app fetches the river data for that spot, follows the water and draws the path. A card then walks you through the journey stage by stage (each stream, river, lake and reservoir by name, with its length), with Next and Previous buttons or a swipe; the camera flies to each stage and the map shows how far along you are. Data exists for two regions so far (the Mississippi basin, and the Colorado River with the Great Basin) and is served from your own machine. The same journey can be read as a list of directions ("Joins the Canadian River after 48 km"); tapping a line jumps to that stage. Restart goes back to the first stage and Reset clears the journey and returns to the globe; either can be taken back with Undo for a few seconds.

## How it works (planned)

1. An offline data pipeline turns a global river network into small tiles plus a trunk file of large rivers per region. Every river segment knows the segment it flows into.
2. Those files are served as static assets. There is no backend.
3. The app finds the segment nearest the tapped point and follows the chain downstream, grouping segments into named stages.

See [docs/architecture.md](docs/architecture.md) and [docs/data-sources.md](docs/data-sources.md).

## Requirements

- Xcode 16 or later (built with Xcode 27.2, Swift 6)
- iOS 18 or later

No third-party dependencies.

## Run

The river data is not hosted yet. Build it with the pipeline (see `pipeline/`), then serve it to the simulator:

```sh
./scripts/serve-data.sh
```

Open `Raindrop.xcodeproj` in Xcode and run the `Raindrop` scheme on a simulator. Without the server the app still runs and says that it cannot reach the river data. To use another address, set `RaindropDataURL` in `Config/Info.plist` or the `RAINDROP_DATA_URL` environment variable in the scheme.

## Check

```sh
./scripts/check.sh
```

Runs the `RaindropCore` unit tests on the host (and the pipeline tests when its environment exists), then builds the app and its UI tests for the iOS Simulator.

```sh
./scripts/ui-test.sh
```

Runs the UI tests in a simulator (iPhone 17 Pro unless you pass another name or id): a drop near Denver, every stage forward and back, the directions, Restart, Reset and Undo. They follow a real journey, so they need the river data for the Mississippi region in `pipeline/out/`; the script starts the data server if it is not running. About a minute and a half.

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
