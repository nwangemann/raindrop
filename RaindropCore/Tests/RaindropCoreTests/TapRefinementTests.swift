import Foundation
import Testing

@testable import RaindropCore

/// A stand-in for the map, with the numbers measured in the simulator at a camera distance of
/// 30,000 km. The flat conversion reads screen offsets as degrees; the globe is then drawn in
/// perspective, so a mark lands short of the aim, by a different amount in each direction.
private struct Globe {
    var centre = ScreenPoint(x: 201, y: 437)
    var latitude = 37.9
    /// What the flat conversion takes one point to be.
    var degreesPerPoint = 0.128
    /// Camera distance from the middle of the Earth, in Earth radii.
    var distance = 5.71
    var scale = 1602.0

    /// Where a mark is drawn when the flat conversion is given `aim`; nil when it is behind the globe.
    func drawn(forAim aim: ScreenPoint) -> ScreenPoint? {
        let phi = (latitude - (aim.y - centre.y) * degreesPerPoint) * .pi / 180
        let lambda = (aim.x - centre.x) * degreesPerPoint * .pi / 180
        guard abs(phi) < .pi / 2, abs(lambda) < .pi else { return nil }
        let phi0 = latitude * .pi / 180
        let x = cos(phi) * sin(lambda)
        let y = cos(phi0) * sin(phi) - sin(phi0) * cos(phi) * cos(lambda)
        let z = sin(phi0) * sin(phi) + cos(phi0) * cos(phi) * cos(lambda)
        guard z > 1 / distance else { return nil }
        return ScreenPoint(x: centre.x + scale * x / (distance - z), y: centre.y - scale * y / (distance - z))
    }
}

/// Runs a refinement against the globe the way the app does; returns the outcome and the final mark.
private func resolve(_ tap: ScreenPoint, on globe: Globe) -> (step: TapRefinement.Step, drawn: ScreenPoint?, steps: Int) {
    var refinement = TapRefinement(tap: tap)
    var drawn = globe.drawn(forAim: refinement.aim)
    while true {
        // A hidden mark reports nothing new, so the app feeds the last position it saw.
        guard let seen = drawn else { return (.reject, nil, refinement.steps) }
        switch refinement.observe(drawn: seen) {
        case .aim(let next): drawn = globe.drawn(forAim: next) ?? seen
        case let end: return (end, seen, refinement.steps)
        }
    }
}

@Test func aTapInTheMiddleIsAcceptedAtOnce() {
    let globe = Globe()
    let result = resolve(globe.centre, on: globe)
    #expect(result.step == .accept)
    #expect(result.steps == 0)
}

@Test(arguments: [
    ScreenPoint(x: 150, y: 380), ScreenPoint(x: 200, y: 250), ScreenPoint(x: 300, y: 300),
    ScreenPoint(x: 40, y: 430), ScreenPoint(x: 360, y: 600), ScreenPoint(x: 200, y: 215),
    ScreenPoint(x: 30, y: 330), ScreenPoint(x: 100, y: 620),
])
func aTapOnTheGlobeEndsWithTheMarkUnderIt(tap: ScreenPoint) throws {
    let globe = Globe()
    // Without refinement these taps are 7 to 60 points out.
    let result = resolve(tap, on: globe)
    #expect(result.step == .accept)
    #expect(try #require(result.drawn).distance(to: tap) <= TapRefinement.tolerance)
    #expect(result.steps <= 6)
}

@Test func tapsAcrossTheScreenResolveExceptAtTheVeryEdge() {
    let globe = Globe()
    var total = 0, steps = 0, unresolved = 0
    for x in stride(from: 20.0, through: 380, by: 40) {
        for y in stride(from: 240.0, through: 680, by: 40) {
            let result = resolve(ScreenPoint(x: x, y: y), on: globe)
            total += 1
            if result.step == .accept { steps += result.steps } else { unresolved += 1 }
        }
    }
    // The corners of this grid are within a few points of the edge of the globe, or past the pole.
    #expect(unresolved <= 6)
    #expect(Double(steps) / Double(total - unresolved) < 5)
}

@Test func aTapCloseToTheEdgeOfTheGlobeStillResolves() throws {
    let globe = Globe()
    let tap = ScreenPoint(x: 201, y: 437 + 0.93 * 285)
    let result = resolve(tap, on: globe)
    #expect(result.step == .accept)
    #expect(try #require(result.drawn).distance(to: tap) <= TapRefinement.looseTolerance)
}

@Test(arguments: [ScreenPoint(x: 200, y: 100), ScreenPoint(x: 10, y: 800)])
func aTapInSpaceIsRejected(tap: ScreenPoint) {
    #expect(resolve(tap, on: Globe()).step == .reject)
}

@Test func aMarkThatDoesNotFollowTheAimIsRejected() {
    var refinement = TapRefinement(tap: ScreenPoint(x: 100, y: 100))
    let stuck = ScreenPoint(x: 140, y: 140)
    #expect(refinement.observe(drawn: stuck) == .aim(ScreenPoint(x: 60, y: 60)))
    #expect(refinement.observe(drawn: stuck) == .reject)
}

@Test func onAFlatMapNothingNeedsCorrecting() {
    var refinement = TapRefinement(tap: ScreenPoint(x: 37, y: 512))
    #expect(refinement.observe(drawn: ScreenPoint(x: 37.2, y: 511.9)) == .accept)
}
