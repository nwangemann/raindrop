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

0. Start the data server in the background: `./scripts/serve-data.sh` (port 8717, serves `pipeline/out/`). Without it every tap ends in "Can't reach the river data".
1. Attach the simulator panel first (iPhone 17 Pro is the usual device).
2. Run `./scripts/check.sh`.
3. Launch `build/Build/Products/Debug-iphonesimulator/Raindrop.app`.
4. Screenshot and drive it by taps. The device is 402x874 points.

The splash covers the globe until the map has drawn (about 1.1 s with its fade, 4.5 s at most); wait for the `splash` identifier to go, or 2 s, before tapping.

## Gotchas

- The app caches data files in its container under `Library/Caches/river-data/v<version>/` and never re-downloads one it has. After rebuilding `pipeline/out/` without a version bump, uninstall the app (`xcrun simctl uninstall booted app.raindrop.Raindrop`) or delete that folder.
- To see the loading state, serve `pipeline/out/` from a server that sleeps a couple of seconds per request; the plain local server answers too fast to catch. To see the offline failure, stop the server and tap somewhere not yet cached.
- From the home camera, swipe (100,350) to (300,420) to bring North America to the middle; a tap at (146,385) then lands in the Mississippi basin and (300,400) in the Atlantic.

- The project file is hand-written (`objectVersion = 77`). Sources under `Raindrop/` are synchronized automatically. Adding a target or a package means editing `project.pbxproj` by hand; keep the 24-character ids in the `A1…` series unique.
- `Info.plist` must stay in `Config/`. Inside `Raindrop/` it would be copied as a resource and the build fails with a duplicate-output error.
- `.tint(.accentColor)` does not compile on map content; write `Color.accentColor`.
- On the globe `MapProxy.convert` acts as if the map were flat (exact at the screen centre, up to 47 pt out at the home zoom). Never use it directly for a tap: `TapResolver` corrects it against where an invisible annotation is drawn. Annotation content reports its position only in the `.global` coordinate space; named spaces do not reach it. To check accuracy: `xcrun simctl launch <device> app.raindrop.Raindrop -tapProbeDistance 30000000` (debug builds), tap, and read the readout at the top (offset in points, steps, ms); a tap places a yellow dot instead of starting a journey.
- Other projects may have a simulator booted too: never pass `booted` to `xcrun simctl`; use the iPhone 17 Pro's id from `xcrun simctl list devices booted`. Otherwise a screenshot or a Reduce Motion switch can land on someone else's device.
- With a journey loaded the stage sheet's Next button is near (334, 759) and Previous near (83, 759); Restart (x 298) and Reset (x 353) are at the card's top right, at y 690 with a one-line title and y 670 with two lines; take them from a screenshot. After either, the Undo button is near x 270, about 55 pt above the card's top (y 616 over a stage card, y 765 over the idle hint), for 6 s. A swipe from (300, 695) to (100, 695) on the card is Next. Tapping the card's last line near (200, 802) opens the directions; its Done button is near (343, 452).
- A tap now starts a 4 s camera dive, a 1 s splash, then a 1.2 s flight to stage 1: a screenshot 2 s after a tap is mid-dive. To see an animation frame by frame, record with `xcrun simctl io <device> recordVideo --codec h264 out.mp4` (stop it with `pkill -INT -f "simctl io"`) and cut frames with AVAssetImageGenerator in a Swift script; there is no ffmpeg. Reduce Motion: `xcrun simctl spawn <device> defaults write com.apple.Accessibility ReduceMotionEnabled -bool true`, then relaunch the app; set it back to false afterwards.
- The simulator tool takes a second or more per call, too slow to catch a 6 s bar or a 5 s fall by screenshots alone. Chain the calls in one message and take timed frames with `xcrun simctl io <device> screenshot` after `python3 -c "import time; time.sleep(n)"`. A tap on Next sent straight after the drop tap misses (the card is still fading in); wait about 0.8 s.
- The simulator swipe that brings North America to the middle does not land the same way twice; take a screenshot and pick the tap point from it.
- A SwiftUI view inside a map `Annotation` only delivers `onGeometryChange` when SwiftUI updates the view; MapKit moving the annotation is not enough. At launch nothing updates `GlobeView`, so it ticks a counter into `TapMark` every 100 ms until the mark reports. Without that the first report arrived only when the splash was dismissed.
- To time something at launch, `NSLog` a marker and read it with `xcrun simctl spawn <device> log stream --predicate 'eventMessage CONTAINS "MARKER"' --style compact` started before the launch.
- Pass `device: ED45F983-7E8A-4559-91BB-4271F43FD8DC` on every simulator tool call. Another project's simulator may be booted, and the tool's default device can switch to it between calls.
- A debug start camera (`-startDistance`, `-tapProbeDistance`) must keep the tap mark in view at launch: the splash waits for the mark's first drawing, and falls back to its 4 s limit without it.
- A negative launch argument value is read as the next key: `-startLongitude -111.89` is ignored. Store it instead (`xcrun simctl spawn <device> defaults write app.raindrop.Raindrop startLongitude -float -111.89`) and delete it afterwards (`defaults delete`). Salt Lake City (40.76, -111.89) gives an inland ending.
- From the home camera: a tap at (330,120) is sky, (200,420) is the North Atlantic, (110,590) is Brazil (land without data).
- Large text: `xcrun simctl ui <device> content_size accessibility-extra-large`, relaunch, look, then set it back with `content_size large`. The about button is at (366,88).
- README media (`docs/media/`): set a clean status bar (`xcrun simctl status_bar <device> override --time 9:41 --batteryState charged --batteryLevel 100`, `clear` afterwards), record `-startDistance 14000000 -perfTour 1` for 31 s, then cut the GIF (5 frames a second, 300 px wide, about 6 MB) and the stills from the video with AVAssetImageGenerator and ImageIO in a Swift script; `sips` converts stills to JPEG. Redo them when the look changes.
- `Raindrop/rivers.pack` (git-ignored, made by `./scripts/pack-data.sh`) makes the app read its data from the bundle and ignore the server. If it exists, the data server does not matter; to test fetching, loading states or the offline card, delete it and rebuild, or launch with `RAINDROP_DATA_URL` set (`SIMCTL_CHILD_RAINDROP_DATA_URL=http://localhost:8717/ xcrun simctl launch …`). Rebuild the pack after rebuilding `pipeline/out/`; a pack of an older container version reads as "can't be followed".
- A simulator tap aimed at a button on the bottom card within about half a second of a drop misses it (the card is still arriving) and lands on the map. Wait 0.8 s. With a one-line title the card's Reset is at (355,672).
- A docs-update script that asserts on old wording stops at the first miss: read its output before committing, or the commit goes out with half the docs.
- The Write tool refuses a file changed by a shell command since it was last read; a refused write leaves the old file in place, so check the build output before trusting a simulator run.

## UI tests

```sh
./scripts/ui-test.sh ED45F983-7E8A-4559-91BB-4271F43FD8DC
```

About 1.5 minutes; starts the data server if it is not answering; log in `build/ui-test.log`. Run it in the background. One test: add `-only-testing:RaindropUITests/JourneyFlowUITests/<name>` to an `xcodebuild ... test` call like the script's.

- The tests launch with `-startDistance 300000` (camera 300 km over Denver; `StartCamera` in `TapProbe.swift`, debug builds) and tap the middle of the window. That drop gives 6 stages ending in the Mississippi River; assert on the count read from `stage-position`, not on a fixed number.
- When a test cannot find an element, print `app.debugDescription` and read the identifiers: an identifier on a container without `.accessibilityElement(children: .contain)` overwrites every child's identifier.
- The UI test target's ids in `project.pbxproj` are `A1…20` to `A1…2A`; the shared scheme in `xcshareddata/xcschemes/Raindrop.xcscheme` lists it under Test. A new test target must be added to that scheme by hand.

## Pipeline

```sh
cd pipeline && .venv/bin/python -m pytest -q
```

Create the environment with `python3 -m venv pipeline/.venv && pipeline/.venv/bin/pip install -r pipeline/requirements.txt`.

- Source data: public bucket `https://geoglows-v2.s3.us-west-2.amazonaws.com/`, files `hydrography/vpu=NNN/streams_NNN.gpkg` (Web Mercator, EPSG:3857). Region 714 is the Mississippi. Save under `pipeline/data/geoglows/`. Downloads run at about 1 MB/s, so run them in the background.
- `python3 -I pipeline/inspect_gpkg.py -v FILE` prints tables, extents and sample rows.
- `load_cached` writes a `.npz` beside the source file; the first load of a region takes a while.
- A partly downloaded `.gpkg` exists on disk but cannot be opened ("database disk image is malformed"); the golden tests error rather than skip until the download finishes.
- Name sources (git-ignored, under `pipeline/data/`): `naturalearth/ne_10m_rivers_lake_centerlines.zip` and `ne_10m_rivers_north_america.zip` from `https://naciscdn.org/naturalearth/10m/physical/` (the links on naturalearthdata.com return an error), and `geonames/allCountries.zip` from `https://download.geonames.org/export/dump/` (423 MB, about 5 minutes). The first `geonames.load_cached` takes 20 s and writes an 84 MB extract beside the zip; later loads take 2 s.
- Name one region and print coverage: `cd pipeline && .venv/bin/python build_names.py data/geoglows/streams_714.gpkg` (about 7 s). The golden name tests skip without the name sources.
- `build_region.py` reads `lakes_NNN.gpkg` from beside the streams file when it is there and marks in-lake reaches and inland-lake endings; without it the flags are simply unset.
- Build one region: `cd pipeline && .venv/bin/python build_region.py data/geoglows/streams_714.gpkg 714 out` (about a minute). The tile golden tests skip until `out/trunk/714.bin` exists. The full pipeline suite takes about 30 s with data present.
- Source geometry is MultiLineString, parts ordered downstream to upstream, and order-2 reaches carry their headwater streams as extra parts. Never concatenate parts blindly; `network.split_parts` handles it.
- The source `.gpkg` has no index on `LINKNO`: `where LINKNO = ?` scans 1.6 GB each time. Build a `LINKNO -> fid` dict in one pass and query by `fid`.
- When printing diagnostics about paths or lakes, summarise; a single journey touches hundreds of reaches.
- All regions build into the same folder, `pipeline/out/`, in any order: `build_region.py` merges a boundary tile with what other regions already wrote there and replaces only its own region's reaches. Region 703 is the Colorado and Great Basin.
- After a change to the container format, delete `pipeline/out/` and rebuild every region (old files fail with "unsupported version"), then re-copy the Swift fixtures in `RaindropCore/Tests/RaindropCoreTests/Fixtures/` from `pipeline/out/` (tiles -105/39, -107/39, -108/39; trunks 714, 703) and bump `ReachFile.supportedVersion`. Hand-built files in the Swift tests carry the version byte too.
- Also in `pipeline/data/naturalearth/`, from the same Natural Earth folder: `ne_10m_lakes.zip`, `ne_10m_lakes_north_america.zip` (lake names) and `ne_10m_coastline.zip` (sea or dry-basin endings), `ne_10m_geography_marine_polys.zip` (the sea's name). Each is optional; `build_region.py` uses what is there.
- `build_region.py` names rivers and lakes when the name sources are in `pipeline/data/`; without them the files have no names and the name tests skip. Adding a tile to the Swift fixtures can make a journey that used to stop at the fixtures' edge run further: check the tracer tests that expect `reachNotFound`.
