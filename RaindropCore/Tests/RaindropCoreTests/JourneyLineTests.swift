import Foundation
import Testing

@testable import RaindropCore

private func denverJourney() async throws -> TracedJourney {
    let tracer = RiverTracer(source: FixtureSource())
    let landing = try await tracer.land(at: Coordinate(latitude: 39.7392, longitude: -104.9903))
    let path = try await tracer.trace(from: landing)
    let origin = Coordinate(latitude: 39.7392, longitude: -104.9903)
    return TracedJourney(journey: Journey(origin: origin, landing: landing, path: path), branch: landing.branch, path: path)
}

@Test func theLineRunsFromTheLandingToTheMouthWithoutRepeatedPoints() async throws {
    let traced = try await denverJourney()
    let line = traced.line
    // The line starts where the drop meets the water, not at the top of the stream it landed on.
    let start = try #require(line.points.first)
    let origin = traced.journey.origin
    let overlandKm = try #require(traced.journey.stages.first { $0.kind == .overland }).lengthKm
    let dx = (start.longitude - origin.longitude) * cos(origin.latitude * .pi / 180)
    let km = (dx * dx + pow(start.latitude - origin.latitude, 2)).squareRoot() * RiverTracer.kmPerDegree
    #expect(abs(km - overlandKm) < 0.02)
    let whole = JourneyLine(branch: traced.branch, path: traced.path)
    #expect(whole.points.first == (traced.branch?.first ?? traced.path[0].points[0]).coordinate)
    #expect(line.points.count <= whole.points.count)
    #expect(line.points.suffix(100) == whole.points.suffix(100))
    #expect(line.points.last == traced.path.last?.points.last?.coordinate)
    #expect(zip(line.points, line.points.dropFirst()).allSatisfy { $0 != $1 })
    let total = traced.path.reduce(traced.branch?.count ?? 0) { $0 + $1.points.count }
    #expect(line.points.count <= total - (traced.path.count - 1))
}

@Test func boundsHoldDenverAndTheGulf() async throws {
    let bounds = try #require(try await denverJourney().line.bounds)
    #expect(bounds.north > 40 && bounds.north < 42)
    #expect(bounds.south > 28.5 && bounds.south < 30)
    #expect(bounds.west < -104.9 && bounds.west > -106)
    #expect(bounds.east > -90 && bounds.east < -88)
    #expect(bounds.extentKm > 1000 && bounds.extentKm < 2000)
    #expect(abs(bounds.center.latitude - (bounds.north + bounds.south) / 2) < 1e-9)
}

@Test func coarserCopiesHaveFewerPointsAndKeepBothEnds() async throws {
    let line = try await denverJourney().line
    let full = line.points(forVisibleKm: 1)
    let city = line.points(forVisibleKm: 300)
    let region = line.points(forVisibleKm: 1500)
    let globe = line.points(forVisibleKm: 40_000)
    #expect(full.count == line.points.count)
    #expect(city.count < full.count)
    #expect(region.count < city.count)
    #expect(globe.count < region.count)
    #expect(globe.count >= 2)
    for copy in [city, region, globe] {
        #expect(copy.first == line.points.first)
        #expect(copy.last == line.points.last)
    }
    // The whole-path view of a 4,000 km journey needs a small share of the points.
    #expect(line.overview.count < line.points.count / 4)
    #expect(line.overview.count > 50)
}

@Test func simplifyingStaysWithinTheTolerance() {
    // A zigzag 0.5 km high along a 100 km east-west line at the equator.
    let step = 1 / RiverTracer.kmPerDegree
    let zigzag = (0...100).map { Coordinate(latitude: $0.isMultiple(of: 2) ? 0 : 0.5 * step, longitude: Double($0) * step) }
    #expect(JourneyLine.simplify(zigzag, toleranceKm: 1).count == 2)
    #expect(JourneyLine.simplify(zigzag, toleranceKm: 0.1).count == zigzag.count)
    // A real corner survives.
    let corner = [
        Coordinate(latitude: 0, longitude: 0), Coordinate(latitude: 0, longitude: 1), Coordinate(latitude: 1, longitude: 1),
    ]
    #expect(JourneyLine.simplify(corner, toleranceKm: 5) == corner)
}

@Test func shortAndEmptyLines() {
    let empty = JourneyLine(points: [])
    #expect(empty.bounds == nil)
    #expect(empty.overview.isEmpty)
    let one = JourneyLine(points: [Coordinate(latitude: 1, longitude: 2)])
    #expect(one.bounds?.extentKm == 0)
    #expect(one.overview.count == 1)
}

@Test func aLineIsCutAtThePointNearestTheDrop() {
    let line = (0...4).map { Coordinate(latitude: 0, longitude: Double($0) * 0.01) }
    // Beside the middle of the second segment.
    let cut = JourneyLine.cut(line, nearest: Coordinate(latitude: 0.002, longitude: 0.015))
    #expect(cut.count == 4)
    #expect(abs(cut[0].longitude - 0.015) < 1e-12 && cut[0].latitude == 0)
    #expect(Array(cut.dropFirst()) == Array(line[2...]))
    // Beside a vertex: no doubled point. Before the start: the whole line. Past the end: its last point.
    #expect(JourneyLine.cut(line, nearest: Coordinate(latitude: 0.001, longitude: 0.02)) == Array(line[2...]))
    #expect(JourneyLine.cut(line, nearest: Coordinate(latitude: 0, longitude: -1)) == line)
    #expect(JourneyLine.cut(line, nearest: Coordinate(latitude: 0, longitude: 1)) == [line[4]])
    #expect(JourneyLine.cut([line[0]], nearest: line[3]) == [line[0]])
}
