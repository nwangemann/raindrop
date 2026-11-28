import Foundation
import Testing

@testable import RaindropCore

private func journey(from start: Coordinate) async throws -> (Journey, [TracedReach]) {
    let tracer = RiverTracer(source: FixtureSource())
    let landing = try await tracer.land(at: start)
    let path = try await tracer.trace(from: landing)
    return (Journey(origin: start, landing: landing, path: path), path)
}

@Test func denverJourneyHasOneStagePerRiver() async throws {
    let (journey, path) = try await journey(from: Coordinate(latitude: 39.7392, longitude: -104.9903))
    #expect(
        journey.stages.map(\.title) == [
            "Over land", "Cherry Creek", "South Platte River", "Platte River", "Missouri River", "Mississippi River",
        ])
    #expect(journey.stages.map(\.kind) == [.overland, .stream, .river, .river, .river, .river])
    #expect(journey.stages.map(\.id) == Array(0..<6))
    // Cherry Creek is 10.3 km long in the data; the drop joins it 2.5 km above its mouth.
    #expect(journey.stages.map { Int($0.lengthKm.rounded()) } == [1, 2, 625, 510, 994, 2013])
    #expect(path[0].lengthM == 10346)
    // The stages cover the path in order, with nothing left out.
    #expect(journey.stages[0].reaches.isEmpty)
    #expect(journey.stages[1].reaches == 0..<1)
    for (a, b) in zip(journey.stages.dropFirst(), journey.stages.dropFirst(2)) {
        #expect(a.reaches.upperBound == b.reaches.lowerBound)
    }
    #expect(journey.stages.last?.reaches.upperBound == path.count)
    #expect(journey.terminus == .ocean(name: "Gulf of Mexico"))
}

@Test func aspenJourneyPassesTheColoradosReservoirs() async throws {
    let (journey, path) = try await journey(from: Coordinate(latitude: 39.1911, longitude: -106.8175))
    #expect(
        journey.stages.map(\.title) == [
            "Over land", "A tributary of the Roaring Fork River", "Roaring Fork River", "Colorado River",
            "Lake Powell", "Colorado River", "Lake Mead", "Colorado River", "Lake Mohave", "Colorado River",
            "Lake Havasu", "Colorado River",
        ])
    let kinds = journey.stages.map(\.kind)
    #expect(kinds[1] == .stream && kinds[2] == .river && kinds[4] == .reservoir && kinds[6] == .reservoir)
    // Lake Powell's outline comes in three pieces with 2 km and 9 km of channel between them.
    #expect(Int(journey.stages[4].lengthKm.rounded()) == 230)
    #expect(Int(journey.stages[6].lengthKm.rounded()) == 139)
    // The river's last 44 km have no name in the data; the stream order has not changed, so it is still the Colorado.
    #expect(Int(journey.stages[11].lengthKm.rounded()) == 478)
    #expect(journey.terminus == .ocean(name: "Gulf of California"))
    #expect(journey.stages.last?.reaches.upperBound == path.count)
    // The whole is the traced path less the part of the first reach above the drop, plus the hop to it.
    let traced = Double(path.reduce(0) { $0 + $1.lengthM }) / 1000
    #expect(journey.totalLengthKm < traced)
    #expect(traced - journey.totalLengthKm < Double(path[0].lengthM) / 1000)
}

private func reach(_ name: String?, order: Int = 3, km: Double = 10, lake: Bool = false, reservoir: Bool = false) -> TracedReach {
    TracedReach(
        id: 1, order: order, lengthM: Int(km * 1000), points: [], name: name, isInLake: lake,
        isInReservoir: reservoir, ending: nil, endingName: nil)
}

private func ending(_ reach: TracedReach, _ ending: ReachFile.Ending, name: String? = nil) -> TracedReach {
    TracedReach(
        id: reach.id, order: reach.order, lengthM: reach.lengthM, points: reach.points, name: reach.name,
        isInLake: reach.isInLake, isInReservoir: reach.isInReservoir, ending: ending, endingName: name)
}

private func landing(distanceKm: Double = 0, branch: [QuantizedPoint]? = nil) throws -> Landing {
    let empty = try ReachFile(data: Data([0x52, 0x44, 0x52, 0x50, 6, 0, 0] + [0, 0, 0, 0, 0, 0, 0, 0] + [0, 0, 0]))
    return Landing(reachID: 1, distanceKm: distanceKm, tile: empty, branch: branch)
}

private let origin = Coordinate(latitude: 40, longitude: -111)

@Test func journeyEndingInAnInlandLakeNamesIt() throws {
    let path = [
        reach(nil), reach(nil), reach("Jordan River", order: 4),
        reach("Great Salt Lake", order: 7, lake: true), ending(reach("Great Salt Lake", order: 7, lake: true), .inlandLake),
    ]
    let journey = Journey(origin: origin, landing: try landing(), path: path)
    #expect(journey.stages.map(\.title) == ["A tributary of the Jordan River", "Jordan River", "Great Salt Lake"])
    #expect(journey.stages.map(\.reaches) == [0..<2, 2..<3, 3..<5])
    #expect(journey.stages.map(\.kind) == [.stream, .river, .lake])
    #expect(journey.terminus == .inlandBasin(name: "Great Salt Lake"))
}

@Test func endingsMapToTheTerminus() throws {
    func terminus(_ last: TracedReach) throws -> Terminus {
        Journey(origin: origin, landing: try landing(), path: [reach("Bear Creek"), last]).terminus
    }
    #expect(try terminus(ending(reach(nil, lake: true), .inlandLake)) == .inlandBasin(name: nil))
    #expect(try terminus(ending(reach("Amargosa River"), .dryBasin)) == .inlandBasin(name: nil))
    #expect(try terminus(ending(reach("Bear Creek"), .ocean)) == .ocean(name: nil))
    #expect(try terminus(ending(reach("Bear Creek"), .ocean, name: "Baltic Sea")) == .ocean(name: "Baltic Sea"))
    #expect(try terminus(reach("Bear Creek")) == .unknown)
}

@Test func unnamedWaterIsDescribedByWhatItLeadsTo() throws {
    func titles(_ path: [TracedReach]) throws -> [String] {
        Journey(origin: origin, landing: try landing(), path: path).stages.map(\.title)
    }
    #expect(try titles([reach(nil), reach("Cherry Creek")]) == ["A tributary of Cherry Creek", "Cherry Creek"])
    #expect(try titles([reach(nil), reach("Utah Lake", lake: true)]) == ["A stream that flows into Utah Lake", "Utah Lake"])
    #expect(
        try titles([reach(nil, order: 6), reach("Salton Sea", order: 6, lake: true)])
            == ["A river that flows into the Salton Sea", "Salton Sea"])
    #expect(try titles([reach(nil), reach(nil, order: 4)]) == ["An unnamed stream"])
    #expect(try titles([reach(nil, order: 6)]) == ["An unnamed river"])
    #expect(try titles([reach(nil, lake: true)]) == ["An unnamed lake"])
    // A lake is described by the river above it, or else the one below.
    #expect(
        try titles([reach("Ohio River", order: 7), reach(nil, order: 7, lake: true), reach("Ohio River", order: 7)])
            == ["Ohio River", "A lake on the Ohio River", "Ohio River"])
    #expect(try titles([reach(nil, lake: true), reach("Rio Grande")]) == ["A lake on the Rio Grande", "Rio Grande"])
    // The lake is skipped over when describing the stream above it.
    #expect(
        try titles([reach(nil), reach(nil, lake: true), reach("Bear River", order: 5)])
            == ["A tributary of the Bear River", "A lake on the Bear River", "Bear River"])
}

@Test func aRiverKeepsItsNameOnlyWhileTheStreamOrderHolds() throws {
    func titles(_ path: [TracedReach]) throws -> [String] {
        Journey(origin: origin, landing: try landing(), path: path).stages.map(\.title)
    }
    #expect(try titles([reach("Jordan River", order: 6), reach(nil, order: 6), reach(nil, order: 6)]) == ["Jordan River"])
    // A larger river joined: the name does not carry over.
    #expect(
        try titles([reach("Jordan River", order: 6), reach(nil, order: 7)]) == ["Jordan River", "An unnamed river"])
    // Across a lake the name carries too.
    #expect(
        try titles([reach("Green River", order: 6), reach("Flaming Gorge Reservoir", order: 6, lake: true, reservoir: true), reach(nil, order: 6)])
            == ["Green River", "Flaming Gorge Reservoir", "Green River"])
    // Upstream of a named river nothing is assumed.
    #expect(try titles([reach(nil, order: 6), reach("Jordan River", order: 6)]).count == 2)
}

@Test func piecesOfOneLakeJoin() throws {
    func titles(_ path: [TracedReach]) throws -> [String] {
        Journey(origin: origin, landing: try landing(), path: path).stages.map(\.title)
    }
    func powell(_ km: Double) -> TracedReach { reach("Lake Powell", order: 8, km: km, lake: true, reservoir: true) }
    func river(_ km: Double) -> TracedReach { reach("Colorado River", order: 8, km: km) }
    func lake(_ km: Double) -> TracedReach { reach(nil, order: 8, km: km, lake: true) }

    // Short river gaps and unnamed water between pieces of one lake belong to it.
    let pieces = [powell(100), river(2), powell(50), lake(30), powell(9), river(400)]
    let journey = Journey(origin: origin, landing: try landing(), path: pieces)
    #expect(journey.stages.map(\.title) == ["Lake Powell", "Colorado River"])
    #expect(journey.stages[0].lengthKm == 191 && journey.stages[0].kind == .reservoir && journey.stages[0].reaches == 0..<5)
    // A real stretch of river between them keeps the pieces apart.
    #expect(try titles([powell(100), river(12), powell(50)]) == ["Lake Powell", "Colorado River", "Lake Powell"])
    #expect(try titles([powell(100), river(6), lake(1), river(6), powell(50)]).count == 5)

    // A sliver without a name joins the lake it touches; a long stretch may be another lake.
    #expect(try titles([river(10), lake(3), powell(100), lake(1), river(10)]) == ["Colorado River", "Lake Powell", "Colorado River"])
    #expect(
        try titles([reach("Lake Oahe", km: 300, lake: true), lake(159), reach("Lake Francis Case", km: 150, lake: true)])
            == ["Lake Oahe", "An unnamed lake", "Lake Francis Case"])
    // Nothing joins across a river gap to a lake without a name.
    #expect(try titles([powell(100), river(2), lake(50), river(10)]).count == 4)
}

@Test func landingOnAHeadwaterAddsItToTheFirstStage() throws {
    // About 1.11 km north to south at the equator.
    let branch = [QuantizedPoint(x: 0, y: 1000), QuantizedPoint(x: 0, y: 0)]
    let unnamed = Journey(origin: origin, landing: try landing(branch: branch), path: [reach(nil), reach("Bear Creek")])
    #expect(unnamed.stages.map(\.title) == ["A tributary of Bear Creek", "Bear Creek"])
    #expect(unnamed.stages[0].startsOnBranch && unnamed.stages[0].reaches == 0..<1)
    #expect(abs(unnamed.stages[0].lengthKm - 11.112) < 0.01)

    // The headwater is not assumed to share the name of the stream it runs into.
    let named = Journey(
        origin: origin, landing: try landing(distanceKm: 0.3, branch: branch), path: [reach("Bear Creek"), reach("Bear Creek")])
    #expect(named.stages.map(\.title) == ["Over land", "A tributary of Bear Creek", "Bear Creek"])
    #expect(named.stages[1].startsOnBranch && named.stages[1].reaches.isEmpty)
    #expect(abs(named.stages[1].lengthKm - 1.112) < 0.01)
    #expect(named.stages[2].reaches == 0..<2 && !named.stages[2].startsOnBranch)
    #expect(named.stages[0].lengthKm == 0.3)
    // Landing on the stream itself: no overland stage.
    #expect(Journey(origin: origin, landing: try landing(distanceKm: 0.01), path: [reach("Bear Creek")]).stages.count == 1)
}

@Test func kindComesFromTheNameThenTheStreamOrder() throws {
    func kind(_ name: String?, order: Int) throws -> WaterBodyKind {
        try #require(Journey(origin: origin, landing: try landing(), path: [reach(name, order: order)]).stages.first).kind
    }
    #expect(try kind("Roaring Fork River", order: 3) == .river)
    #expect(try kind("Tug Fork", order: 7) == .stream)
    #expect(try kind("Rio Grande", order: 2) == .river)
    #expect(try kind("Amazonas", order: 9) == .river)
    #expect(try kind("Amazonas", order: 2) == .stream)
    #expect(try kind(nil, order: 5) == .river && kind(nil, order: 4) == .stream)
}

@Test func articleFollowsTheKindOfName() {
    #expect(Stage.withArticle("Colorado River") == "the Colorado River")
    #expect(Stage.withArticle("Río Bravo") == "the Río Bravo")
    #expect(Stage.withArticle("Salton Sea") == "the Salton Sea")
    #expect(Stage.withArticle("Cherry Creek") == "Cherry Creek")
    #expect(Stage.withArticle("Lake Powell") == "Lake Powell")
}

@Test func theShareOfALineAboveTheDropIsMeasuredAlongIt() {
    // A straight line running south, 0.03 degrees long.
    let line = [4_003_000, 4_002_000, 4_001_000, 4_000_000].map { QuantizedPoint(x: -10_500_000, y: Int32($0)) }
    #expect(abs(Journey.shareUpstream(of: line, from: Coordinate(latitude: 40.0225, longitude: -104.99)) - 0.25) < 0.01)
    #expect(Journey.shareUpstream(of: line, from: Coordinate(latitude: 41, longitude: -105)) == 0)
    #expect(abs(Journey.shareUpstream(of: line, from: Coordinate(latitude: 39, longitude: -105)) - 1) < 1e-9)
    #expect(Journey.shareUpstream(of: [], from: Coordinate(latitude: 0, longitude: 0)) == 0)
}
