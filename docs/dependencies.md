# Dependencies

## App

None beyond Apple frameworks: SwiftUI, MapKit, and Core Location for one thing only, naming the sea at a point (no location permission is asked for or used).

## Core

None. Tests use Swift Testing, which ships with the toolchain.

## Data pipeline (offline, not shipped)

| Package | Version | Use |
|---|---|---|
| numpy | 2.0.2 | Arrays for geometry and the reach graph |
| pytest | 8.4.2 | Tests |

Python 3.9 or later. See `pipeline/requirements.txt`.

## Tooling

- Xcode 16 or later (developed with Xcode 27.2, Swift 6.4).

Adding a dependency requires an ADR.
