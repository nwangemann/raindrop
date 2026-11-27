import Foundation
import Testing

@testable import RaindropCore

/// Serves the fixture files as a server would, counts requests, and can be told to fail.
actor StubFetcher: ReachFileFetcher {
    private(set) var requests: [String] = []
    private var failure: ReachFileFetchError?
    private var overrides: [String: Data] = [:]
    private var delay: Duration?

    func fail(with failure: ReachFileFetchError?) { self.failure = failure }
    func serve(_ data: Data, at path: String) { overrides[path] = data }
    func setDelay(_ delay: Duration?) { self.delay = delay }

    func fetch(path: String) async throws -> Data? {
        requests.append(path)
        if let delay { try? await Task.sleep(for: delay) }
        if let failure { throw failure }
        if let data = overrides[path] { return data }
        return Self.fixture(path)
    }

    static func fixture(_ path: String) -> Data? {
        guard let base = Bundle.module.resourceURL else { return nil }
        return try? Data(contentsOf: base.appendingPathComponent("Fixtures/\(path)"))
    }
}

/// A fresh, empty cache folder for one test.
func temporaryCacheRoot() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("raindrop-tests-\(UUID().uuidString)", isDirectory: true)
}

private let denverTile = "tiles/-105/39.bin"

@Test func fetchesOnceThenServesFromMemory() async throws {
    let fetcher = StubFetcher()
    let source = CachedReachFileSource(fetcher: fetcher, cacheRoot: temporaryCacheRoot())
    let first = try #require(try await source.tile(lon: -105, lat: 39))
    let second = try #require(try await source.tile(lon: -105, lat: 39))
    #expect(first.count == 608)
    #expect(second.count == 608)
    #expect(await fetcher.requests == [denverTile])
}

@Test func secondLaunchReadsTheDiskCacheWithoutTheNetwork() async throws {
    let root = temporaryCacheRoot()
    let fetcher = StubFetcher()
    _ = try await CachedReachFileSource(fetcher: fetcher, cacheRoot: root).trunk(region: 714)
    let cached = root.appendingPathComponent("v\(ReachFile.supportedVersion)/trunk/714.bin")
    #expect(FileManager.default.fileExists(atPath: cached.path))

    // A new source over the same folder, with the network down.
    await fetcher.fail(with: .offline)
    let relaunched = CachedReachFileSource(fetcher: fetcher, cacheRoot: root)
    #expect(try await relaunched.trunk(region: 714).count == 13687)
    #expect(await fetcher.requests == ["trunk/714.bin"])
}

@Test func aTileTheServerLacksIsNilAndAskedForOnce() async throws {
    let fetcher = StubFetcher()
    let source = CachedReachFileSource(fetcher: fetcher, cacheRoot: temporaryCacheRoot())
    #expect(try await source.tile(lon: 0, lat: 0) == nil)
    #expect(try await source.tile(lon: 0, lat: 0) == nil)
    #expect(await fetcher.requests == ["tiles/0/0.bin"])
}

@Test func aMissingTrunkIsAnError() async throws {
    let source = CachedReachFileSource(fetcher: StubFetcher(), cacheRoot: temporaryCacheRoot())
    await #expect(throws: MissingReachFile(path: "trunk/1.bin")) {
        _ = try await source.trunk(region: 1)
    }
}

@Test func aFailedFetchIsNotRememberedAndCanBeRetried() async throws {
    let fetcher = StubFetcher()
    let source = CachedReachFileSource(fetcher: fetcher, cacheRoot: temporaryCacheRoot())
    await fetcher.fail(with: .offline)
    await #expect(throws: ReachFileFetchError.offline) {
        _ = try await source.tile(lon: -105, lat: 39)
    }
    await fetcher.fail(with: nil)
    #expect(try await source.tile(lon: -105, lat: 39) != nil)
    #expect(await fetcher.requests.count == 2)
}

@Test func badBytesFromTheServerAreNotCached() async throws {
    let root = temporaryCacheRoot()
    let fetcher = StubFetcher()
    await fetcher.serve(Data("<html>not found</html>".utf8), at: denverTile)
    let source = CachedReachFileSource(fetcher: fetcher, cacheRoot: root)
    await #expect(throws: ReachFile.DecodeError.self) {
        _ = try await source.tile(lon: -105, lat: 39)
    }
    let cached = root.appendingPathComponent("v\(ReachFile.supportedVersion)/\(denverTile)")
    #expect(!FileManager.default.fileExists(atPath: cached.path))
}

@Test func aDamagedCachedFileIsFetchedAgain() async throws {
    let root = temporaryCacheRoot()
    let cached = root.appendingPathComponent("v\(ReachFile.supportedVersion)/\(denverTile)")
    try FileManager.default.createDirectory(at: cached.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data([1, 2, 3]).write(to: cached)

    let fetcher = StubFetcher()
    let source = CachedReachFileSource(fetcher: fetcher, cacheRoot: root)
    #expect(try await source.tile(lon: -105, lat: 39)?.count == 608)
    #expect(await fetcher.requests == [denverTile])
    #expect(try Data(contentsOf: cached) == StubFetcher.fixture(denverTile))
}

@Test func cachesOfOtherFormatVersionsAreDeleted() async throws {
    let root = temporaryCacheRoot()
    let old = root.appendingPathComponent("v1/trunk", isDirectory: true)
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data([0]).write(to: old.appendingPathComponent("714.bin"))

    let source = CachedReachFileSource(fetcher: StubFetcher(), cacheRoot: root)
    _ = try await source.tile(lon: -105, lat: 39)
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("v1").path))
}

@Test func simultaneousRequestsShareOneDownload() async throws {
    let fetcher = StubFetcher()
    await fetcher.setDelay(.milliseconds(50))
    let source = CachedReachFileSource(fetcher: fetcher, cacheRoot: temporaryCacheRoot())
    async let a = source.tile(lon: -105, lat: 39)
    async let b = source.tile(lon: -105, lat: 39)
    let counts = try await [a?.count, b?.count]
    #expect(counts == [608, 608])
    #expect(await fetcher.requests == [denverTile])
}

@Test func memoryHoldsOnlyTheNewestFilesButDiskHoldsAll() async throws {
    let fetcher = StubFetcher()
    let source = CachedReachFileSource(fetcher: fetcher, cacheRoot: temporaryCacheRoot(), memoryLimit: 1)
    _ = try await source.tile(lon: -105, lat: 39)
    _ = try await source.tile(lon: -107, lat: 39)
    _ = try await source.tile(lon: -105, lat: 39)
    // The third read came from disk, not the network.
    #expect(await fetcher.requests == [denverTile, "tiles/-107/39.bin"])
}

@Test func httpStatusesMapToFileMissingOrFailure() throws {
    let data = Data([7])
    #expect(try HTTPReachFileFetcher.body(data, status: 200) == data)
    #expect(try HTTPReachFileFetcher.body(data, status: 404) == nil)
    #expect(try HTTPReachFileFetcher.body(data, status: 403) == nil)
    #expect(throws: ReachFileFetchError.server(status: 500)) {
        _ = try HTTPReachFileFetcher.body(data, status: 500)
    }
    #expect(HTTPReachFileFetcher.failure(for: URLError(.cannotConnectToHost)) as? ReachFileFetchError == .offline)
    #expect(HTTPReachFileFetcher.failure(for: URLError(.timedOut)) as? ReachFileFetchError == .offline)
    #expect(HTTPReachFileFetcher.failure(for: URLError(.cancelled)) is CancellationError)
}

@Test func theTracerRunsOverTheCachedSource() async throws {
    let fetcher = StubFetcher()
    let source = CachedReachFileSource(fetcher: fetcher, cacheRoot: temporaryCacheRoot())
    let tracer = RiverTracer(source: source)
    let landing = try await tracer.land(at: Coordinate(latitude: 39.7392, longitude: -104.9903))
    let path = try await tracer.trace(from: landing)
    #expect(path.count == 864)
    #expect(await fetcher.requests == [denverTile, "trunk/714.bin"])
}
