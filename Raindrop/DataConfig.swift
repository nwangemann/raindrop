import Foundation
import RaindropCore

/// Where the river data comes from and where it is cached.
enum DataConfig {
    /// The folder that holds `tiles/` and `trunk/`: the `RAINDROP_DATA_URL`
    /// environment variable if set, else `RaindropDataURL` in Info.plist.
    static var baseURL: URL {
        let configured =
            ProcessInfo.processInfo.environment["RAINDROP_DATA_URL"]
            ?? Bundle.main.object(forInfoDictionaryKey: "RaindropDataURL") as? String
        return configured.flatMap(URL.init(string:)) ?? URL(string: "http://localhost:8717/")!
    }

    static func makeSource() -> CachedReachFileSource {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return CachedReachFileSource(
            fetcher: HTTPReachFileFetcher(baseURL: baseURL),
            cacheRoot: caches.appendingPathComponent("river-data", isDirectory: true)
        )
    }
}
