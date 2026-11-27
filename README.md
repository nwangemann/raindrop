# Raindrop

Tap any point on Earth and follow a raindrop from where it lands to where it ends: the streams, tributaries, rivers and lakes it passes through on the way to the ocean.

An educational iOS app for curious adults. Status: **early scaffold**. The globe, splash screen and tap-to-drop work; tracing works in the offline data pipeline (verified on the Mississippi basin) but is not in the app yet.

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

Open `Raindrop.xcodeproj` in Xcode and run the `Raindrop` scheme on a simulator.

## Check

```sh
./scripts/check.sh
```

Runs the `RaindropCore` unit tests on the host, then builds the app for the iOS Simulator.

## Layout

| Path | What |
|---|---|
| `Raindrop/` | The SwiftUI app (views, assets) |
| `RaindropCore/` | Swift package with the pure logic and its tests; no UI imports |
| `pipeline/` | Offline Python tools that turn source river data into the app's data files |
| `Config/` | Info.plist additions (launch screen) |
| `scripts/` | Local checks |
| `docs/` | Architecture, decisions, data sources |

## Licence

MIT. See [LICENSE](LICENSE). Data sources carry their own licences; see [docs/data-sources.md](docs/data-sources.md).
