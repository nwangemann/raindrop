import Foundation

/// Why a data file could not be fetched.
public enum ReachFileFetchError: Error, Equatable, Sendable {
    /// The server could not be reached: no connection, or it did not answer in time.
    case offline
    /// The server answered with a status that is neither success nor "not found".
    case server(status: Int)
}

/// Gets the bytes of a data file by its path below the data root
/// (`tiles/-105/39.bin`, `trunk/714.bin`).
public protocol ReachFileFetcher: Sendable {
    /// The file's bytes, or nil if the server has no such file.
    func fetch(path: String) async throws -> Data?
}

/// Fetches data files over HTTP from a static file server.
public struct HTTPReachFileFetcher: ReachFileFetcher {
    private let baseURL: URL
    private let session: URLSession

    /// - Parameter baseURL: the folder that holds `tiles/` and `trunk/`.
    public init(baseURL: URL, timeout: TimeInterval = 15) {
        self.baseURL = baseURL
        // The files are cached on disk by `CachedReachFileSource`; a second copy
        // in the URL cache would only use space.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = timeout
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    public func fetch(path: String) async throws -> Data? {
        let url = baseURL.appendingPathComponent(path)
        do {
            let (data, response) = try await session.data(from: url)
            return try Self.body(data, status: (response as? HTTPURLResponse)?.statusCode ?? 200)
        } catch let error as URLError {
            throw Self.failure(for: error)
        }
    }

    /// What a response means: the file, no such file, or a failure.
    static func body(_ data: Data, status: Int) throws -> Data? {
        switch status {
        case 200..<300: return data
        // Some static hosts answer 403 for an object that does not exist.
        case 403, 404, 410: return nil
        default: throw ReachFileFetchError.server(status: status)
        }
    }

    static func failure(for error: URLError) -> any Error {
        switch error.code {
        case .cancelled: return CancellationError()
        case .badServerResponse, .cannotDecodeContentData, .cannotDecodeRawData, .cannotParseResponse:
            return ReachFileFetchError.server(status: 0)
        default: return ReachFileFetchError.offline
        }
    }
}

/// A data file the tracer needs is not on the server.
public struct MissingReachFile: Error, Equatable, Sendable {
    public let path: String
}

/// Supplies data files to the tracer: from memory, else from the cache folder
/// on disk, else from the fetcher, which then fills both.
///
/// Files are kept under `<cache root>/v<format version>/`, with the same paths
/// as on the server. Folders of other format versions are deleted. A file that
/// does not decode is never written to the cache, and a cached file that no
/// longer decodes is deleted and fetched again.
public actor CachedReachFileSource: ReachFileSource {
    private let fetcher: any ReachFileFetcher
    private let root: URL
    private let directory: URL
    private let memoryLimit: Int
    private var removedOldVersions = false

    private var memory: [String: ReachFile] = [:]
    /// Paths in `memory`, oldest first.
    private var memoryOrder: [String] = []
    /// Paths the server said it does not have. Kept only for this run, so new data shows up after a restart.
    private var missing: Set<String> = []
    /// Loads under way, so two requests for one file share one download.
    private var inFlight: [String: Task<ReachFile?, any Error>] = [:]

    /// - Parameters:
    ///   - cacheRoot: a folder the system may empty, such as the app's caches folder.
    ///   - memoryLimit: how many decoded files to keep in memory.
    public init(fetcher: any ReachFileFetcher, cacheRoot: URL, memoryLimit: Int = 48) {
        self.fetcher = fetcher
        root = cacheRoot
        directory = cacheRoot.appendingPathComponent("v\(ReachFile.supportedVersion)", isDirectory: true)
        self.memoryLimit = max(memoryLimit, 1)
    }

    public static func tilePath(lon: Int, lat: Int) -> String { "tiles/\(lon)/\(lat).bin" }
    public static func trunkPath(region: Int) -> String { "trunk/\(region).bin" }

    public func tile(lon: Int, lat: Int) async throws -> ReachFile? {
        try await file(Self.tilePath(lon: lon, lat: lat))
    }

    public func trunk(region: Int) async throws -> ReachFile {
        let path = Self.trunkPath(region: region)
        guard let file = try await file(path) else { throw MissingReachFile(path: path) }
        return file
    }

    private func file(_ path: String) async throws -> ReachFile? {
        if let file = memory[path] { return file }
        if missing.contains(path) { return nil }
        if let task = inFlight[path] { return try await task.value }

        // Not tied to the caller's task: if the person taps elsewhere while a
        // file downloads, the download still finishes and is cached.
        let task = Task { try await self.load(path) }
        inFlight[path] = task
        defer { inFlight[path] = nil }
        return try await task.value
    }

    private func load(_ path: String) async throws -> ReachFile? {
        removeOldVersions()
        let url = directory.appendingPathComponent(path)
        if let data = try? Data(contentsOf: url) {
            if let file = try? ReachFile(data: data) {
                remember(file, at: path)
                return file
            }
            try? FileManager.default.removeItem(at: url)
        }

        guard let data = try await fetcher.fetch(path: path) else {
            missing.insert(path)
            return nil
        }
        let file = try ReachFile(data: data)
        // A cache that cannot be written is not an error: the file is simply fetched again next time.
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        remember(file, at: path)
        return file
    }

    private func remember(_ file: ReachFile, at path: String) {
        if memory.updateValue(file, forKey: path) == nil { memoryOrder.append(path) }
        while memoryOrder.count > memoryLimit {
            memory[memoryOrder.removeFirst()] = nil
        }
    }

    private func removeOldVersions() {
        guard !removedOldVersions else { return }
        removedOldVersions = true
        let entries = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for entry in entries where entry.lastPathComponent != directory.lastPathComponent {
            try? FileManager.default.removeItem(at: entry)
        }
    }
}
