import Foundation

/// A whole set of data files in one file, so an app can carry its river data with it.
///
/// The pipeline writes it (`pipeline/raindrop_pipeline/pack.py` has the layout): a short index of
/// paths, then the files' bytes. The index is read once; each file is a slice of the pack, so a
/// pack opened as a memory-mapped file costs almost no memory until its files are used.
public struct ReachFilePack: Sendable {
    public enum PackError: Error, Equatable, Sendable {
        case notAPack
        case unsupportedVersion(Int)
        /// The index ends early, or a file runs past the end of the pack.
        case truncated
    }

    public static let supportedVersion = 1

    private let data: Data
    private let index: [String: Range<Int>]

    /// The paths in the pack, such as `tiles/-105/39.bin`.
    public var paths: [String] { index.keys.sorted() }

    public init(data: Data) throws {
        let bytes = [UInt8](data.prefix(12))
        guard bytes.count == 12, Array(bytes[0..<4]) == Array("RDPK".utf8) else { throw PackError.notAPack }
        guard Int(bytes[4]) == Self.supportedVersion else { throw PackError.unsupportedVersion(Int(bytes[4])) }
        let count = Int(Self.integer(bytes[8..<12]))

        var index: [String: Range<Int>] = [:]
        index.reserveCapacity(count)
        var position = 12
        let base = data.startIndex
        for _ in 0..<count {
            guard position + 2 <= data.count else { throw PackError.truncated }
            let pathLength = Int(Self.integer(data[(base + position)..<(base + position + 2)]))
            let entryEnd = position + 2 + pathLength + 12
            guard entryEnd <= data.count else { throw PackError.truncated }
            let pathStart = base + position + 2
            guard let path = String(data: data[pathStart..<(pathStart + pathLength)], encoding: .utf8) else {
                throw PackError.notAPack
            }
            let numbers = pathStart + pathLength
            let offset = Self.integer(data[numbers..<(numbers + 8)])
            let length = Self.integer(data[(numbers + 8)..<(numbers + 12)])
            guard offset <= UInt64(data.count), offset + length <= UInt64(data.count) else { throw PackError.truncated }
            index[path] = Int(offset)..<Int(offset + length)
            position = entryEnd
        }
        self.data = data
        self.index = index
    }

    /// Opens a pack on disk without reading it all into memory.
    public init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    /// The bytes of one file, or nil if the pack does not hold it.
    public func file(at path: String) -> Data? {
        guard let range = index[path] else { return nil }
        let base = data.startIndex
        // A copy with its own storage and indices from zero, as the decoders expect.
        return Data(data[(base + range.lowerBound)..<(base + range.upperBound)])
    }

    private static func integer<Bytes: Sequence>(_ bytes: Bytes) -> UInt64 where Bytes.Element == UInt8 {
        var value: UInt64 = 0
        for (shift, byte) in bytes.enumerated() { value |= UInt64(byte) << UInt64(8 * shift) }
        return value
    }
}

/// Serves data files from a pack. A path the pack does not hold is "no such file", which the
/// tracer reads as a place with no river data.
public struct PackedReachFileFetcher: ReachFileFetcher {
    private let pack: ReachFilePack

    public init(pack: ReachFilePack) {
        self.pack = pack
    }

    public func fetch(path: String) async throws -> Data? {
        pack.file(at: path)
    }
}
