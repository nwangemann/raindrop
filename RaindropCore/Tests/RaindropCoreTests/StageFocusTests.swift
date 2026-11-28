import Foundation
import Testing

@testable import RaindropCore

private let denver = Coordinate(latitude: 39.7392, longitude: -104.9903)

private func denverJourney() async throws -> TracedJourney {
    let tracer = RiverTracer(source: FixtureSource())
    let landing = try await tracer.land(at: denver)
    let path = try await tracer.trace(from: landing)
    return TracedJourney(journey: Journey(origin: denver, landing: landing, path: path), branch: landing.branch, path: path)
}

@Test func stagesCoverTheLineEndToEndInOrder() async throws {
    let traced = try await denverJourney()
    let ranges = traced.journey.stages.compactMap { traced.line.pointRange(of: $0) }
    #expect(ranges.count == traced.journey.stages.filter { $0.kind != .overland }.count)
    #expect(ranges.first?.lowerBound == 0)
    #expect(ranges.last?.upperBound == traced.line.points.count - 1)
    // Each stage starts on the point where the one before ends.
    for (before, after) in zip(ranges, ranges.dropFirst()) {
        #expect(before.upperBound == after.lowerBound)
        #expect(before.lowerBound < before.upperBound)
    }
}

@Test func aStageEndsWhereItsLastReachEnds() async throws {
    let traced = try await denverJourney()
    for stage in traced.journey.stages where !stage.reaches.isEmpty {
        let range = try #require(traced.line.pointRange(of: stage))
        let lastReach = traced.path[stage.reaches.upperBound - 1]
        #expect(traced.line.points[range.upperBound] == lastReach.points.last?.coordinate)
    }
}

@Test func theOverlandStageLooksAtTheDropAndTheWater() async throws {
    let traced = try await denverJourney()
    try #require(traced.journey.stages.first?.kind == .overland)
    let water = try #require(traced.line.points.first)
    #expect(traced.overland == [denver, water])
    let focus = try #require(traced.focus(onStage: 0))
    #expect(focus.current == nil)
    #expect(focus.travelled == nil)
    for point in [denver, water] {
        #expect((focus.region.south...focus.region.north).contains(point.latitude))
        #expect((focus.region.west...focus.region.east).contains(point.longitude))
    }
    // A hop of a few hundred metres still gets a view about 2 km across, not a street corner.
    #expect(focus.region.latitudeSpan > StageFocus.minimumSpan - 1e-9)
    #expect(focus.region.latitudeSpan < 0.2)
}

@Test func aRiverStageIsFramedWithRoomAndMarksWhatWasTravelled() async throws {
    let traced = try await denverJourney()
    let index = try #require(traced.journey.stages.firstIndex { $0.name == "Missouri River" })
    let focus = try #require(traced.focus(onStage: index))
    let current = try #require(focus.current)
    #expect(focus.travelled == 0...current.lowerBound)
    let box = try #require(GeoBounds(around: traced.line.points[current]))
    #expect(focus.region.south < box.south && focus.region.north > box.north)
    #expect(focus.region.west < box.west && focus.region.east > box.east)
    #expect(abs(focus.region.latitudeSpan - box.latitudeSpan * 1.5) < 1e-9)
    // The Missouri below the Platte runs from Nebraska to St. Louis.
    #expect(box.west < -95 && box.east > -91)
    // The first stage on the line has nothing travelled before it.
    let first = try #require(traced.journey.stages.firstIndex { $0.kind != .overland })
    #expect(traced.focus(onStage: first)?.travelled == nil)
    #expect(traced.focus(onStage: traced.journey.stages.count) == nil)
    #expect(traced.focus(onStage: -1) == nil)
}

@Test func aStretchIsDrawnAsCoarselyAsTheWholeLineAndKeepsItsEnds() async throws {
    let traced = try await denverJourney()
    let line = traced.line
    let stage = try #require(traced.journey.stages.first { $0.name == "Missouri River" })
    let range = try #require(line.pointRange(of: stage))
    let full = line.points(in: range, forVisibleKm: 1)
    #expect(full == Array(line.points[range]))
    let coarse = line.points(in: range, forVisibleKm: 1500)
    #expect(coarse.count < full.count / 4)
    #expect(coarse.first == line.points[range.lowerBound])
    #expect(coarse.last == line.points[range.upperBound])
    // Stretches cut from one copy, laid end to end, are that copy.
    let whole = line.points(forVisibleKm: 1500)
    let before = line.points(in: 0...range.lowerBound, forVisibleKm: 1500)
    let after = line.points(in: range.upperBound...line.points.count - 1, forVisibleKm: 1500)
    let joined = Set(before + coarse + after)
    #expect(Set(whole).isSubset(of: joined))
    #expect(joined.count <= whole.count + 2)
    // Out-of-range ends are clamped; a single point is a single point.
    #expect(line.points(in: 5...5, forVisibleKm: 40_000) == [line.points[5]])
    #expect(line.points(in: 0...1_000_000_000, forVisibleKm: 40_000).last == line.points.last)
    #expect(JourneyLine(points: []).points(in: 0...3, forVisibleKm: 10).isEmpty)
}

@Test func aLineWithoutAPathHasNoStageRanges() {
    let line = JourneyLine(points: [Coordinate(latitude: 0, longitude: 0), Coordinate(latitude: 1, longitude: 1)])
    #expect(line.pointRange(of: Stage(id: 0, name: "X", kind: .river, lengthKm: 1, reaches: 0..<1)) == nil)
    #expect(line.pointRange(of: Stage(id: 0, name: nil, kind: .overland, lengthKm: 1)) == nil)
}

@Test func paddingKeepsTheCentreAndAMinimumSize() {
    let box = GeoBounds(south: 10, west: 20, north: 12, east: 20.001)
    let padded = box.padded(by: 1.5, minimumSpan: 0.02)
    #expect(padded.center.latitude == 11)
    #expect(abs(padded.center.longitude - 20.0005) < 1e-9)
    #expect(abs(padded.latitudeSpan - 3) < 1e-9)
    #expect(abs(padded.longitudeSpan - 0.02) < 1e-9)
    let polar = GeoBounds(south: 80, west: 0, north: 90, east: 1).padded(by: 2, minimumSpan: 0.02)
    #expect(polar.north == 90)
    #expect(GeoBounds(around: [Coordinate]()) == nil)
}

@Test func lengthsReadWell() {
    let us = Locale(identifier: "en_US")
    #expect(Stage.lengthText(km: 0.084, locale: us) == "80 m")
    #expect(Stage.lengthText(km: 0.001, locale: us) == "10 m")
    #expect(Stage.lengthText(km: 0, locale: us) == "0 m")
    #expect(Stage.lengthText(km: 0.75, locale: us) == "750 m")
    #expect(Stage.lengthText(km: 0.997, locale: us) == "1.0 km")
    #expect(Stage.lengthText(km: 4.24, locale: us) == "4.2 km")
    #expect(Stage.lengthText(km: 9.96, locale: us) == "10 km")
    #expect(Stage.lengthText(km: 1480.4, locale: us) == "1,480 km")
    #expect(Stage.lengthText(km: .nan, locale: us) == "0 m")
    #expect(Stage(id: 0, name: nil, kind: .stream, lengthKm: 12.6).lengthText(locale: us) == "13 km")
    #expect(Stage(id: 0, name: nil, kind: .overland, lengthKm: 0.084).detailText(locale: us) == "80 m to the nearest water")
    #expect(Stage(id: 0, name: "X", kind: .river, lengthKm: 628).detailText(locale: us) == "River · 628 km")
    #expect(WaterBodyKind.allCases.map(\.label) == ["Over land", "Stream", "River", "Lake", "Reservoir"])
}

@Test func theCursorSaysWhereItIsInTheJourney() {
    let journey = Journey(
        origin: denver,
        stages: [
            Stage(id: 0, name: "A", kind: .stream, lengthKm: 10),
            Stage(id: 1, name: "B", kind: .river, lengthKm: 30),
            Stage(id: 2, name: "C", kind: .river, lengthKm: 60),
        ],
        terminus: .unknown
    )
    var cursor = JourneyCursor(journey: journey)
    #expect(cursor.positionText == "Stage 1 of 3")
    #expect(cursor.shareBefore == 0)
    #expect(cursor.shareOfCurrent == 0.1)
    cursor.next()
    cursor.next()
    #expect(cursor.positionText == "Stage 3 of 3")
    #expect(cursor.shareBefore == 0.4)
    #expect(cursor.shareOfCurrent == 0.6)
    let empty = JourneyCursor(journey: Journey(origin: denver, stages: [], terminus: .unknown))
    #expect(empty.shareBefore == 0 && empty.shareOfCurrent == 0)
}
