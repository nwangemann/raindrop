import Foundation
import Testing

@testable import RaindropCore

/// Builds a pack the way the pipeline does.
private func makePack(_ files: [(String, [UInt8])], version: UInt8 = 1) -> Data {
    func little<T: FixedWidthInteger>(_ value: T) -> [UInt8] { withUnsafeBytes(of: value.littleEndian) { Array($0) } }
    let sorted = files.sorted { $0.0 < $1.0 }
    var offset = 12 + sorted.reduce(0) { $0 + 2 + $1.0.utf8.count + 12 }
    var bytes = Array("RDPK".utf8) + [version, 0, 0, 0] + little(UInt32(sorted.count))
    for (path, contents) in sorted {
        bytes += little(UInt16(path.utf8.count)) + Array(path.utf8) + little(UInt64(offset)) + little(UInt32(contents.count))
        offset += contents.count
    }
    for (_, contents) in sorted { bytes += contents }
    return Data(bytes)
}

@Test func aPackGivesBackEachFile() throws {
    let pack = try ReachFilePack(data: makePack([("trunk/714.bin", [9, 8, 7]), ("tiles/-105/39.bin", [1, 2, 3, 4])]))
    #expect(pack.paths == ["tiles/-105/39.bin", "trunk/714.bin"])
    #expect(pack.file(at: "tiles/-105/39.bin") == Data([1, 2, 3, 4]))
    #expect(pack.file(at: "trunk/714.bin") == Data([9, 8, 7]))
    #expect(pack.file(at: "tiles/0/0.bin") == nil)
    // The bytes come back as data of their own, counted from zero.
    #expect(pack.file(at: "trunk/714.bin")?.startIndex == 0)
}

@Test func aPackCutFromALargerBufferStillReads() throws {
    let whole = Data([0xFF, 0xFF, 0xFF]) + makePack([("a.bin", [5, 6])])
    let pack = try ReachFilePack(data: whole.dropFirst(3))
    #expect(pack.file(at: "a.bin") == Data([5, 6]))
}

@Test func anEmptyPackHoldsNothing() throws {
    let pack = try ReachFilePack(data: makePack([]))
    #expect(pack.paths.isEmpty)
}

@Test func whatIsNotAPackIsRefused() {
    #expect(throws: ReachFilePack.PackError.notAPack) { try ReachFilePack(data: Data("hello, world".utf8)) }
    #expect(throws: ReachFilePack.PackError.notAPack) { try ReachFilePack(data: Data()) }
    #expect(throws: ReachFilePack.PackError.unsupportedVersion(2)) {
        try ReachFilePack(data: makePack([("a.bin", [1])], version: 2))
    }
    let good = makePack([("a.bin", [1, 2, 3, 4])])
    #expect(throws: ReachFilePack.PackError.truncated) { try ReachFilePack(data: good.dropLast(2)) }
    #expect(throws: ReachFilePack.PackError.truncated) { try ReachFilePack(data: good.prefix(15)) }
}

/// Every fixture data file with its path below the fixtures folder.
private func fixtureFiles() throws -> [(String, [UInt8])] {
    let fixtures = try #require(Bundle.module.resourceURL?.appendingPathComponent("Fixtures"))
    let found = try FileManager.default.subpathsOfDirectory(atPath: fixtures.path).filter { $0.hasSuffix(".bin") }
    return try found.map { ($0, Array(try Data(contentsOf: fixtures.appendingPathComponent($0)))) }
}

@Test func theTracerFollowsAJourneyOutOfAPack() async throws {
    // The same fixture files the other tests fetch one by one, packed into a single file.
    let files = try fixtureFiles()
    try #require(!files.isEmpty)
    let fetcher = PackedReachFileFetcher(pack: try ReachFilePack(data: makePack(files)))
    let source = CachedReachFileSource(fetcher: fetcher, cacheRoot: temporaryCacheRoot())
    let tracer = RiverTracer(source: source)
    let landing = try await tracer.land(at: Coordinate(latitude: 39.7392, longitude: -104.9903))
    let path = try await tracer.trace(from: landing)
    #expect(path.count == 864)
    #expect(path.last?.endingName == "Gulf of Mexico")
}
