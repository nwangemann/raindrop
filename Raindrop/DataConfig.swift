import Foundation
import RaindropCore

/// Where the river data comes from and where it is cached.
enum DataConfig {
    /// The address set for this run in the scheme's environment, if any. It always wins.
    private static var chosenURL: URL? {
        ProcessInfo.processInfo.environment["RAINDROP_DATA_URL"].flatMap(URL.init(string:))
    }

    /// The folder that holds `tiles/` and `trunk/`: the `RAINDROP_DATA_URL`
    /// environment variable if set, else `RaindropDataURL` in Info.plist.
    static var baseURL: URL {
        let configured = Bundle.main.object(forInfoDictionaryKey: "RaindropDataURL") as? String
        return chosenURL ?? configured.flatMap(URL.init(string:)) ?? URL(string: "http://localhost:8717/")!
    }

    /// The river data built into the app, when it was there at build time: `rivers.pack`,
    /// made by `scripts/pack-data.sh`. With it the app needs no server.
    static var bundledPack: ReachFilePack? {
        guard let url = Bundle.main.url(forResource: "rivers", withExtension: "pack") else { return nil }
        return try? ReachFilePack(contentsOf: url)
    }

    /// Data comes from the bundled pack if there is one, unless an address was chosen for this run.
    /// A place the pack does not cover then reads as not mapped; nothing is fetched.
    static func makeFetcher() -> any ReachFileFetcher {
        if chosenURL == nil, let pack = bundledPack {
            return PackedReachFileFetcher(pack: pack)
        }
        return HTTPReachFileFetcher(baseURL: baseURL)
    }

    static func makeSource() -> CachedReachFileSource {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return CachedReachFileSource(
            fetcher: makeFetcher(),
            cacheRoot: caches.appendingPathComponent("river-data", isDirectory: true)
        )
    }
}
