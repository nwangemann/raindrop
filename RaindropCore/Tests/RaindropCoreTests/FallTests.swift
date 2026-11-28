import Foundation
import Testing

@testable import RaindropCore

@Test func aFallFromTheGlobeEndsAtTheLandingHeight() throws {
    let fall = Fall(fromDistance: 30_000_000)
    #expect(fall.duration == Fall.longest)
    #expect(abs(try #require(fall.keyframes.last).distance - Fall.landingDistance) < 0.001)
    #expect(abs(fall.keyframes.reduce(0) { $0 + $1.duration } - fall.duration) < 1e-9)
    #expect(fall.approach < fall.duration)
}

@Test func theCameraOnlyEverGetsCloser() {
    let fall = Fall(fromDistance: 30_000_000)
    let distances = [30_000_000] + fall.keyframes.map(\.distance)
    #expect(zip(distances, distances.dropFirst()).allSatisfy { $0 > $1 })
}

@Test func theFallStartsSlowlyAndLandsSoftly() {
    let fall = Fall(fromDistance: 30_000_000)
    // Zoom speed is the logarithm of the factor between neighbouring keyframes.
    let distances = [30_000_000] + fall.keyframes.map(\.distance)
    let factors = zip(distances, distances.dropFirst()).map { log($0 / $1) }
    let fastest = factors.max()!
    #expect(factors.first! < fastest / 4)
    #expect(factors.last! < fastest / 4)
}

@Test func aShorterDropTakesLessTime() {
    #expect(Fall(fromDistance: 200_000).duration < Fall(fromDistance: 30_000_000).duration)
    #expect(Fall(fromDistance: 5_000).duration == Fall.shortest)
}

@Test(arguments: [1_000.0, 0, -5, .nan])
func aCameraAlreadyLowDoesNotClimb(start: Double) {
    let fall = Fall(fromDistance: start)
    let ceiling = start.isFinite && start > 0 ? start : Fall.landingDistance
    #expect(fall.keyframes.allSatisfy { $0.distance <= ceiling + 0.001 })
    #expect(fall.duration == Fall.shortest)
}
