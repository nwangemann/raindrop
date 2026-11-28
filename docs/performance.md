# Performance

Budgets for the first release, and what was measured. Everything here was measured on 27 November 2026 in the iOS Simulator (iPhone 17 Pro, iOS 26.5) on an Apple-silicon Mac, with a debug build and the river data served from the same machine. A phone is slower than the simulator's host and a real server is further away, so these numbers show where the app stands, not what a person will see. Nothing has been measured on a device yet.

| Budget | Measured | Verdict |
| --- | --- | --- |
| Launch to a usable globe: under 1.5 s | Map drawn 0.58 to 0.63 s after the launch command (four launches); the splash is gone about 0.5 s later | Met in the simulator |
| Follow a journey once its files are on the phone: under 100 ms | 28 ms with the files in memory, 87 ms reading them from the disk cache (Denver to the Gulf of Mexico: 864 reaches, 4,151 km) | Met in the simulator |
| Fetch and decode a journey's files: under 1 s on a fast connection | 101 ms for one tile and one trunk file, 580 KB together, from a server on the same machine | Met locally; not measured over a real network |
| Memory: under 150 MB on a long journey | 58 MB on the idle globe; 135 to 143 MB once a journey is open; 208 MB after stepping through all six stages of the Denver journey, peak 160 MB on the way | **Missed** |
| Download size: under 5 MB | Release build for a device: 1.6 MB on disk, 0.4 MB zipped. No river data is bundled | Met |

## Notes

- **Memory.** The same regional view with no journey loaded takes 64 MB, so about 140 MB is added over a session that drops, dives to 4 km and flies through the stages. The river data itself is small (a journey's line is a few tens of kilobytes). Whether the growth is map imagery kept from each zoom level or the drawn line has not been separated yet; that is the open item here.
- **The Amazon.** The memory budget names the Amazon basin, the largest there is. Its data is not built yet; the Denver journey is the longest available.
- **Tap correction.** Finding the place under a tap on the globe takes 2 to 5 rounds with the map, 280 ms at worst in the simulator. It happens before the camera's dive and is not counted in the journey times above.

## How to measure

- Debug builds log `RDPERF map ready` when the map has drawn and `RDPERF load <seconds> s` after every drop. Read them with `xcrun simctl spawn <device> log stream --predicate 'eventMessage CONTAINS "RDPERF"' --style compact`, started before the launch.
- `JourneyModel.lastLoadSeconds` holds the same load time; a core test prints it for the Denver journey read from the test fixtures.
- Memory: `footprint <pid>` on the Mac, with the pid from `xcrun simctl spawn <device> launchctl list`.
- Size: build the Release configuration for `generic/platform=iOS` with `CODE_SIGNING_ALLOWED=NO` and measure `Raindrop.app`.
- A cold load needs an empty cache: uninstall the app first.
