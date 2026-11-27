---
name: raindrop-dev
description: How to build, test, run and verify the Raindrop iOS app. Use before running checks, launching the app in the simulator, or adding files or targets to the Xcode project.
---

# Raindrop development

## Check

```sh
./scripts/check.sh
```

Runs `swift test` for `RaindropCore` on the host, then an `xcodebuild` simulator build into `build/`. On failure it prints only the diagnostics; the full log is `build/check.log`.

Core only (fast loop):

```sh
swift test --package-path RaindropCore
```

## Run in the simulator

1. Attach the simulator panel first (iPhone 17 Pro is the usual device).
2. Run `./scripts/check.sh`.
3. Launch `build/Build/Products/Debug-iphonesimulator/Raindrop.app`.
4. Screenshot and drive it by taps. The device is 402x874 points.

The splash covers the globe for about 1.7 s after launch; wait before tapping.

## Gotchas

- The project file is hand-written (`objectVersion = 77`). Sources under `Raindrop/` are synchronized automatically. Adding a target or a package means editing `project.pbxproj` by hand; keep the 24-character ids in the `A1…` series unique.
- `Info.plist` must stay in `Config/`. Inside `Raindrop/` it would be copied as a resource and the build fails with a duplicate-output error.
- `.tint(.accentColor)` does not compile on map content; write `Color.accentColor`.
- On the far-zoomed globe, `MapProxy.convert` is imprecise: a tap landed about 35 points from the marker it produced. Verify tap accuracy at closer zoom before relying on it.
