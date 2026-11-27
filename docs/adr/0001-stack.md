# ADR 1: Native Swift, MapKit, static precomputed data

Date: 2026-11-27. Status: accepted.

## Context

Raindrop must feel fluid, load fast and stay small. It targets iOS first. The river network for the whole planet is millions of segments, far too large to ship in the app.

## Decision

- **SwiftUI in Swift 6** for the app. React Native was the alternative; it adds a JavaScript runtime and a larger bundle, and pays off only when Android or web is a near-term goal, which it is not.
- **MapKit** for the map. It ships with the OS, has a globe, camera animation and polylines, and costs nothing in app size. MapLibre is the fallback if custom vector tiles are ever needed.
- **A local Swift package (`RaindropCore`)** for all non-UI logic, so it is tested on the host in milliseconds.
- **Precomputed static data, no backend.** An offline pipeline bakes the river network into per-basin files on a CDN. Tracing runs on the device.
- **Hand-written Xcode project** using a file-system-synchronized group, so no project generator is required.
- **iOS 18 minimum**, iPhone only, portrait only for the MVP.

## Consequences

- No server to run or pay for; journeys work for any basin already downloaded.
- All tracing accuracy depends on the pipeline, which must be tested against known journeys.
- Android would be a separate app. The data files and their format would be reused.
