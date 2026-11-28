# Performance

Budgets for the first release, and what was measured. Everything here was measured on 27 November 2026 in the iOS Simulator (iPhone 17 Pro, iOS 26.5) on an Apple-silicon Mac, with a debug build and the river data served from the same machine. A phone is slower than the simulator's host and a real server is further away, so these numbers show where the app stands, not what a person will see. Nothing has been measured on a device yet.

| Budget | Measured | Verdict |
| --- | --- | --- |
| Launch to a usable globe: under 1.5 s | Map drawn 0.58 to 0.63 s after the launch command (four launches); the splash is gone about 0.5 s later | Met in the simulator |
| Follow a journey once its files are on the phone: under 100 ms | 28 ms with the files in memory, 87 ms reading them from the disk cache (Denver to the Gulf of Mexico: 864 reaches; 4,151 km as measured then, 4,145 km since the stretch above the drop stopped being counted) | Met in the simulator |
| Fetch and decode a journey's files: under 1 s on a fast connection | 101 ms for one tile and one trunk file, 580 KB together, from a server on the same machine | Met locally; not measured over a real network |
| Memory: under 150 MB on a long journey (original budget) | 58 MB on the idle globe; 151 to 212 MB after one full Denver journey (five runs); levels off at 250 to 265 MB over six journeys in one session, peak 345 MB | **Missed, and revised**: see Memory below |
| Memory, revised: no growth from journey to journey, and the app's own river data bounded | From the second journey to the sixth: 254, 251, 253, 253, 263, 265 MB. Decoded river files in memory are capped at 48 | Met in the simulator |
| Download size: under 5 MB | Release build for a device: 1.6 MB on disk, 0.4 MB zipped. No river data is bundled. A demo build that packs the two built regions is about 24 MB, over this budget by design | Met |

## Notes

- **Memory.** The original budget assumed the app's own data would dominate. It does not: the memory is the map's imagery. Measured with a scripted tour (drop near Denver, dive, step through all six stages), one run ends between 151 and 212 MB. Leaving the journey's lines off the map changes nothing (151 MB against 155 and 159), and neither does drawing the map without terrain (153 MB). Six tours in one session, with a reset in between, climb to 254 MB by the second and then hold: 251, 253, 253, 263, 265 MB. So this is a cache MapKit fills as the camera visits new places and zoom levels and then keeps at a level, not a leak, and nothing the app allocates. The app has no way to shrink it short of zooming less. A simulated memory warning did not reduce it in the simulator; what a phone under real memory pressure does has not been checked. The budget is therefore restated as what the app can answer for: memory must not keep growing from journey to journey, and its own decoded river files stay capped (48 files, a few megabytes).
- **The Amazon.** The memory budget names the Amazon basin, the largest there is. Its data is not built yet; the Denver journey is the longest available.
- **Tap correction.** Finding the place under a tap on the globe takes 2 to 5 rounds with the map, 280 ms at worst in the simulator. It happens before the camera's dive and is not counted in the journey times above.

## How to measure

- Debug builds log `RDPERF map ready` when the map has drawn and `RDPERF load <seconds> s` after every drop. Read them with `xcrun simctl spawn <device> log stream --predicate 'eventMessage CONTAINS "RDPERF"' --style compact`, started before the launch.
- A repeatable session: launch a debug build with `-startDistance 300000 -perfTour <n>`. It drops near Denver once the map is ready and steps through every stage, n times over, resetting in between, and logs `RDPERF tour <i> done`. `-perfNoLines 1` leaves the journey's lines off the map and `-perfFlat 1` draws the map without terrain, to see what each costs.
- `JourneyModel.lastLoadSeconds` holds the same load time; a core test prints it for the Denver journey read from the test fixtures.
- Memory: `footprint <pid>` on the Mac, with the pid from `xcrun simctl spawn <device> launchctl list`.
- Size: build the Release configuration for `generic/platform=iOS` with `CODE_SIGNING_ALLOWED=NO` and measure `Raindrop.app`.
- A cold load needs an empty cache: uninstall the app first.
