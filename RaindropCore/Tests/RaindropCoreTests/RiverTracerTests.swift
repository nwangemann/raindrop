import Foundation
import Testing

@testable import RaindropCore

/// Serves the real files in `Fixtures/`, built by the pipeline, and records what
/// was asked for: the tile around Denver, a tile on the Continental Divide that
/// holds reaches of two regions, the tile west of it, and the trunks of both
/// regions (714 is the Mississippi, 703 the Colorado).
actor FixtureSource: ReachFileSource {
    private(set) var requests: [String] = []
    private var cache: [String: ReachFile] = [:]

    func tile(lon: Int, lat: Int) async throws -> ReachFile? {
        try load("tiles/\(lon)/\(lat).bin")
    }

    func trunk(region: Int) async throws -> ReachFile {
        guard let file = try load("trunk/\(region).bin") else { throw TraceError.noRiverData }
        return file
    }

    private func load(_ path: String) throws -> ReachFile? {
        if let cached = cache[path] { return cached }
        guard let base = Bundle.module.resourceURL else { return nil }
        let url = base.appendingPathComponent("Fixtures/\(path)")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        requests.append(path)
        let file = try ReachFile(data: Data(contentsOf: url))
        cache[path] = file
        return file
    }
}

private let denver = Coordinate(latitude: 39.7392, longitude: -104.9903)

@Test func decodesTileFixture() async throws {
    let tile = try #require(try await FixtureSource().tile(lon: -105, lat: 39))
    #expect(tile.kind == .tile)
    #expect(tile.regions == [714])
    #expect(tile.count == 608)
    #expect(tile.branchCount == 282)
    #expect(tile.ids == tile.ids.sorted())
    // Every branch ends where its reach begins.
    for branch in 0..<tile.branchCount {
        #expect(tile.branchLine(branch).last == tile.line(tile.branchParents[branch]).first)
    }
}

@Test func decodesTrunkFixture() async throws {
    let trunk = try await FixtureSource().trunk(region: 714)
    #expect(trunk.kind == .trunk)
    #expect(trunk.count == 13687)
    #expect(trunk.branchCount == 0)
    #expect(trunk.orders.allSatisfy { $0 >= 6 })
    #expect(trunk.index(of: 760_021_611) != nil)
    #expect(trunk.index(of: 1) == nil)
    // Lakes and endings, as counted by the pipeline for the same file.
    #expect((0..<trunk.count).count { trunk.isInLake($0) } == 1958)
    let endings = (0..<trunk.count).filter { trunk.ending($0) != nil }
    #expect(endings.allSatisfy { trunk.downstream[$0] == ReachFile.noDownstream })
    #expect(endings.filter { trunk.ending($0) == .inlandLake }.map { trunk.ids[$0] } == [760_084_906])
    // The Mississippi's mouth and three other large rivers on the Gulf coast.
    #expect(
        endings.filter { trunk.ending($0) == .ocean }.map { trunk.ids[$0] }
            == [760_021_611, 760_061_521, 760_071_454, 760_091_453])
    #expect(endings.count == 5)
    #expect(trunk.orders.max() == 9)
}

@Test func coloradoTrunkMarksInlandLakeEndings() async throws {
    let trunk = try await FixtureSource().trunk(region: 703)
    #expect((0..<trunk.count).count { trunk.isInLake($0) } == 710)
    let endings = (0..<trunk.count).filter { trunk.ending($0) != nil }
    let lakeEndings = endings.filter { trunk.ending($0) == .inlandLake }
    #expect(lakeEndings.count == 5 && lakeEndings.allSatisfy { trunk.isInLake($0) })
    #expect(lakeEndings.map { trunk.ids[$0] }.contains(710_504_497))
    // The Colorado reaches the sea; sixteen large rivers end in dry basins.
    #expect(endings.filter { trunk.ending($0) == .ocean }.map { trunk.ids[$0] }.contains(710_431_167))
    #expect(endings.count { trunk.ending($0) == .ocean } == 3 && endings.count { trunk.ending($0) == .dryBasin } == 16)
}

@Test func denverJourneyMatchesPipelineReference() async throws {
    let source = FixtureSource()
    let tracer = RiverTracer(source: source)

    let landing = try await tracer.land(at: denver)
    #expect(landing.reachID == 760_737_988)
    #expect(abs(landing.distanceKm - 0.5562) < 0.001)
    #expect(landing.branch == nil)

    let path = try await tracer.trace(from: landing)
    // Values printed by the pipeline's reference tracer for the same point.
    #expect(path.count == 864)
    #expect(path.reduce(0) { $0 + $1.lengthM } == 4_152_586)
    #expect(path.reduce(Int64(0)) { $0 + $1.id } == 657_180_806_324)
    #expect(path.prefix(5).map(\.id) == [760_737_988, 760_747_968, 760_734_655, 760_723_006, 760_791_228])
    #expect(path.suffix(3).map(\.id) == [760_071_500, 760_049_883, 760_021_611])
    #expect(path.reduce(0) { $0 + $1.points.count } == 5828)

    // Ends at the mouth of the Mississippi, and the line is unbroken.
    #expect(path.last?.points.last == QuantizedPoint(x: -8_925_216, y: 2_909_288))
    for (a, b) in zip(path, path.dropFirst()) {
        #expect(a.points.last == b.points.first)
    }
    // Stream order never falls on the way down.
    #expect(zip(path, path.dropFirst()).allSatisfy { $0.order <= $1.order })

    // The Missouri's reservoirs lie upstream of where this journey joins it.
    #expect(path.count { $0.isInLake } == 0)
    #expect(path.last?.ending == .ocean && path.last?.endingName == "Gulf of Mexico")
    #expect(path.dropLast().allSatisfy { $0.ending == nil })

    // One tile and the trunk: nothing else was read.
    #expect(await source.requests == ["tiles/-105/39.bin", "trunk/714.bin"])
}

@Test func decodesTileSharedByTwoRegions() async throws {
    let source = FixtureSource()
    let tile = try #require(try await source.tile(lon: -107, lat: 39))
    #expect(tile.regions == [714, 703])
    #expect(tile.count == 618)
    #expect(tile.branchCount == 290)
    let regions = (0..<tile.count).map { tile.region(of: $0) }
    #expect(regions.count { $0 == 714 } == 118)
    #expect(regions.count { $0 == 703 } == 500)
    #expect((0..<tile.count).count { tile.isInLake($0) } == 9)
    #expect(tile.orders.max() == 5)
    // A one-region file answers with its only region.
    let denverTile = try #require(try await source.tile(lon: -105, lat: 39))
    #expect(denverTile.region(of: 0) == 714)
}

/// East of the divide the water heads for the Mississippi, west of it for the
/// Colorado. The eastern journey leaves the fixture tiles on a small stream, so
/// it stops at a reach the fixtures lack; the western one runs to the end of
/// the Colorado. What matters here is which trunk each one asked for.
@Test(arguments: [
    (Coordinate(latitude: 39.22588, longitude: -106.43922), Int64(760_004_201), Int64(760_663_164), 714),
    (Coordinate(latitude: 39.78311, longitude: -106.71989), Int64(710_454_566), nil, 703),
])
func journeyFromTheDivideAsksOnlyForItsOwnTrunk(
    start: Coordinate, reach: Int64, firstReachOutsideFixtures: Int64?, region: Int
) async throws {
    let source = FixtureSource()
    let tracer = RiverTracer(source: source)
    let landing = try await tracer.land(at: start)
    #expect(landing.reachID == reach)
    if let firstReachOutsideFixtures {
        await #expect(throws: TraceError.reachNotFound(firstReachOutsideFixtures)) {
            try await tracer.trace(from: landing)
        }
    } else {
        let path = try await tracer.trace(from: landing)
        #expect(path.first?.name == "Alkali Creek" && path.contains { $0.name == "Lake Mead" && $0.isInReservoir })
    }
    let requests = await source.requests
    #expect(requests.first == "tiles/-107/39.bin")
    #expect(requests.filter { $0.hasPrefix("trunk") } == ["trunk/\(region).bin"])
}

/// A file with one reach (id 5, no downstream, length 100 m, a one-point line) and the given order byte.
/// The ending's name index is present only when the order byte has an ending.
private func oneReachFile(orderByte: UInt8, names: [UInt8] = [0], nameIndex: UInt8 = 0, endingName: UInt8 = 0) -> Data {
    Data(
        [0x52, 0x44, 0x52, 0x50, 6, 1, 1, 0xCA, 0x02] + [0, 0, 0, 0, 0, 0, 0, 0] + [1, 5, 0, orderByte, 100]
            + names + [nameIndex] + (orderByte & 0x60 != 0 ? [endingName] : []) + [1, 2, 2, 0]
    )
}

@Test func readsTheNameOfTheSeaAJourneyEndsIn() throws {
    let table: [UInt8] = [1, 3] + Array("Sea".utf8)
    let atSea = try ReachFile(data: oneReachFile(orderByte: 7 | 2 << 5, names: table, endingName: 1))
    #expect(atSea.ending(0) == .ocean && atSea.endingName(0) == "Sea" && atSea.name(0) == nil)
    #expect(try ReachFile(data: oneReachFile(orderByte: 7 | 2 << 5, names: table)).endingName(0) == nil)
    #expect(try ReachFile(data: oneReachFile(orderByte: 7, names: table)).endingName(0) == nil)
    #expect(throws: ReachFile.DecodeError.invalid("name index")) {
        try ReachFile(data: oneReachFile(orderByte: 7 | 2 << 5, names: table, endingName: 2))
    }
}

@Test func readsNamesAndTheReservoirFlag() throws {
    let table: [UInt8] = [2, 3] + Array("Río".utf8).prefix(3) + [4] + Array("Río".utf8)
    let named = try ReachFile(data: oneReachFile(orderByte: 7 | 0x90, names: table, nameIndex: 2))
    #expect(named.names == ["Rí", "Río"] && named.name(0) == "Río")
    #expect(named.isInLake(0) && named.isInReservoir(0))
    let plain = try ReachFile(data: oneReachFile(orderByte: 7 | 0x10))
    #expect(plain.names.isEmpty && plain.name(0) == nil && !plain.isInReservoir(0))
    // The reservoir bit means nothing outside a lake.
    #expect(try !ReachFile(data: oneReachFile(orderByte: 7 | 0x80)).isInReservoir(0))
    #expect(throws: ReachFile.DecodeError.invalid("name index")) {
        try ReachFile(data: oneReachFile(orderByte: 7, names: table, nameIndex: 3))
    }
    #expect(throws: ReachFile.DecodeError.invalid("name")) {
        try ReachFile(data: oneReachFile(orderByte: 7, names: [1, 1, 0xFF], nameIndex: 1))
    }
}

@Test func orderByteCarriesLakeFlagAndEnding() throws {
    let plain = try ReachFile(data: oneReachFile(orderByte: 7))
    #expect(plain.orders == [7] && !plain.isInLake(0) && plain.ending(0) == nil)
    let lakeEnd = try ReachFile(data: oneReachFile(orderByte: 7 | 0x10 | 1 << 5))
    #expect(lakeEnd.orders == [7] && lakeEnd.isInLake(0) && lakeEnd.ending(0) == .inlandLake)
    #expect(try ReachFile(data: oneReachFile(orderByte: 3 | 2 << 5)).ending(0) == .ocean)
    #expect(try ReachFile(data: oneReachFile(orderByte: 3 | 3 << 5)).ending(0) == .dryBasin)
}

@Test func traceReportsLakeAndEndingOfTheLastReach() async throws {
    struct OneFile: ReachFileSource {
        let file: ReachFile
        func tile(lon: Int, lat: Int) async throws -> ReachFile? { lon == 0 && lat == 0 ? file : nil }
        func trunk(region: Int) async throws -> ReachFile { file }
    }
    let file = try ReachFile(data: oneReachFile(orderByte: 4 | 0x10 | 1 << 5))
    let tracer = RiverTracer(source: OneFile(file: file))
    let path = try await tracer.trace(from: try await tracer.land(at: Coordinate(latitude: 0.00002, longitude: 0.00002)))
    #expect(path.count == 1)
    #expect(path[0].isInLake && path[0].ending == .inlandLake && path[0].order == 4)
}

@Test func rejectsRegionIndexOutOfRange() throws {
    // Two regions, one reach (id 5, no downstream, order 2) whose region index is 2.
    var bytes: [UInt8] = [0x52, 0x44, 0x52, 0x50, 6, 0, 2, 0xCA, 0x02, 0xBF, 0x02]
    bytes += [0, 0, 0, 0, 0, 0, 0, 0]  // origin
    bytes += [1, 5, 0, 2]  // count, id, link, order
    let tail: [UInt8] = [100, 0, 0, 1, 2, 2, 0]  // length, no names, no name, one-point line, no branches
    #expect(throws: ReachFile.DecodeError.invalid("region index")) { try ReachFile(data: Data(bytes + [2] + tail)) }
    let file = try ReachFile(data: Data(bytes + [1] + tail))
    #expect(file.region(of: 0) == 703)
}

@Test func landingOnAHeadwaterStartsAlongItsBranch() async throws {
    let tracer = RiverTracer(source: FixtureSource())
    // The midpoint of a headwater stream in the tile, taken from the pipeline.
    let landing = try await tracer.land(at: Coordinate(latitude: 39.82744, longitude: -104.68424))
    #expect(landing.reachID == 760_403_514)
    #expect(landing.distanceKm < 0.001)
    let branch = try #require(landing.branch)

    let path = try await tracer.trace(from: landing)
    #expect(path.count == 853)
    #expect(branch.last == path.first?.points.first)
}

@Test func journeyLeavingTheAvailableTilesReportsTheMissingReach() async throws {
    let tracer = RiverTracer(source: FixtureSource())
    // This stream flows south out of the fixture tile before reaching a large river.
    let landing = try await tracer.land(at: Coordinate(latitude: 39.01988, longitude: -104.21406))
    await #expect(throws: TraceError.reachNotFound(760_501_756)) {
        try await tracer.trace(from: landing)
    }
}

@Test func landingFarFromDataFails() async {
    let tracer = RiverTracer(source: FixtureSource())
    await #expect(throws: TraceError.noRiverData) {
        try await tracer.land(at: Coordinate(latitude: 10, longitude: 10))
    }
}

@Test func rejectsFilesThatAreNotOurs() throws {
    #expect(throws: ReachFile.DecodeError.notARaindropFile) { try ReachFile(data: Data("NOPE....".utf8)) }
    #expect(throws: ReachFile.DecodeError.truncated) { try ReachFile(data: Data("RD".utf8)) }
    #expect(throws: ReachFile.DecodeError.unsupportedVersion(9)) {
        try ReachFile(data: Data([0x52, 0x44, 0x52, 0x50, 9, 0, 0]))
    }
}

@Test func rejectsTruncatedAndPaddedFiles() async throws {
    guard let base = Bundle.module.resourceURL else { return }
    let data = try Data(contentsOf: base.appendingPathComponent("Fixtures/tiles/-105/39.bin"))
    #expect(throws: ReachFile.DecodeError.self) { try ReachFile(data: data.prefix(data.count / 2)) }
    #expect(throws: ReachFile.DecodeError.trailingBytes) { try ReachFile(data: data + Data([0])) }
}

@Test func unzigzagMatchesPipeline() {
    #expect([0, 1, 2, 3, 4].map { ByteReader.unzigzag($0) } == [0, -1, 1, -2, 2])
}

@Test func distanceToLineUsesSegmentsNotJustVertices() {
    let line: [QuantizedPoint] = [QuantizedPoint(x: -10_000_000, y: 4_000_000), QuantizedPoint(x: -9_900_000, y: 4_000_000)]
    let point = Coordinate(latitude: 40.01, longitude: -99.5)
    let km = RiverTracer.distanceKm(from: point, to: line[...], cosLat: cos(40.01 * .pi / 180))
    #expect(abs(km - 1.112) < 0.01)
}
