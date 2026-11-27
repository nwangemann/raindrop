import Testing

@testable import RaindropCore

private let denver = Journey(
    origin: Coordinate(latitude: 39.7392, longitude: -104.9903),
    stages: [
        Stage(id: 1, name: nil, kind: .overland, lengthKm: 0.5),
        Stage(id: 2, name: "South Platte River", kind: .river, lengthKm: 600),
        Stage(id: 3, name: "Platte River", kind: .river, lengthKm: 500),
        Stage(id: 4, name: "Missouri River", kind: .river, lengthKm: 950),
        Stage(id: 5, name: "Mississippi River", kind: .river, lengthKm: 1900),
    ],
    terminus: .ocean(name: "Gulf of Mexico")
)

@Test func totalLengthSumsStages() {
    #expect(denver.totalLengthKm == 3950.5)
}

@Test func cursorStartsAtFirstStage() {
    let cursor = JourneyCursor(journey: denver)
    #expect(cursor.current?.kind == .overland)
    #expect(!cursor.canGoBack)
    #expect(cursor.canGoForward)
}

@Test func cursorStepsForwardAndBack() {
    var cursor = JourneyCursor(journey: denver)
    cursor.next()
    cursor.next()
    #expect(cursor.current?.name == "Platte River")
    #expect(cursor.distanceBeforeKm == 600.5)
    cursor.previous()
    #expect(cursor.current?.name == "South Platte River")
}

@Test func cursorStopsAtBothEnds() {
    var cursor = JourneyCursor(journey: denver)
    cursor.previous()
    #expect(cursor.index == 0)
    for _ in 0..<10 { cursor.next() }
    #expect(cursor.current?.name == "Mississippi River")
    #expect(!cursor.canGoForward)
}

@Test func restartReturnsToStart() {
    var cursor = JourneyCursor(journey: denver)
    cursor.next()
    cursor.next()
    cursor.restart()
    #expect(cursor.index == 0)
}

@Test func emptyJourneyHasNoCurrentStage() {
    var cursor = JourneyCursor(
        journey: Journey(origin: Coordinate(latitude: 0, longitude: 0), stages: [], terminus: .ocean(name: nil))
    )
    cursor.next()
    #expect(cursor.current == nil)
    #expect(!cursor.canGoForward)
}

@Test func coordinateFormatsWithHemispheres() {
    #expect(denver.origin.formatted == "39.74° N, 104.99° W")
    #expect(Coordinate(latitude: -33.8688, longitude: 151.2093).formatted == "33.87° S, 151.21° E")
    #expect(Coordinate(latitude: 0.004, longitude: -0.996).formatted == "0.00° N, 1.00° W")
}

@Test func coordinateValidity() {
    #expect(denver.origin.isValid)
    #expect(!Coordinate(latitude: 91, longitude: 0).isValid)
    #expect(!Coordinate(latitude: 0, longitude: -181).isValid)
}
