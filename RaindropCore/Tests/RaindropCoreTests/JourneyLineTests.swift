import Foundation
import Testing

@testable import RaindropCore

private func denverJourney() async throws -> TracedJourney {
    let tracer = RiverTracer(source: FixtureSource())
    let landing = try await tracer.land(at: Coordinate(latitude: 39.7392, longitude: -104.9903))
    let path = try await tracer.trace(from: landing)
    return TracedJourney(
        journey: Journey(origin: landing.tile.line(0).first!.coordinate, landing: landing, path: path),
        branch: landing.branch, path: path
    )
}

@Test func theLineRunsFromTheLandingToTheMouthWithoutRepeatedPoints() async throws {
    let traced = try await denverJourney()
    let line = traced.line
    let start = (traced.branch?.first ?? traced.path[0].points[0]).coordinate
    #expect(line.points.first == start)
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
