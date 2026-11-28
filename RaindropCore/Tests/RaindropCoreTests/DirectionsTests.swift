import Foundation
import Testing

@testable import RaindropCore

private let origin = Coordinate(latitude: 36, longitude: -98)
private let us = Locale(identifier: "en_US")

private func journey(_ stages: [(String?, WaterBodyKind, Double)], ending: Terminus = .ocean(name: "Gulf of Mexico")) -> Journey {
    Journey(
        origin: origin,
        stages: stages.enumerated().map { Stage(id: $0, name: $1.0, kind: $1.1, lengthKm: $1.2) },
        terminus: ending
    )
}

@Test func directionsReadLikeARoute() {
    let lines = journey([
        (nil, .overland, 0.88), ("Deer Creek", .stream, 47), ("Canadian River", .river, 451),
        ("Eufaula Lake", .reservoir, 40), ("Canadian River", .river, 43), ("Arkansas River", .river, 600),
        ("Mississippi River", .river, 1015),
    ]).directions
    #expect(
        lines.map(\.title) == [
            "Runs over land to Deer Creek", "Starts down Deer Creek", "Joins the Canadian River", "Enters Eufaula Lake",
            "Flows out into the Canadian River", "Joins the Arkansas River", "Joins the Mississippi River",
            "Reaches the Gulf of Mexico",
        ]
    )
    #expect(lines.map(\.stageIndex) == [0, 1, 2, 3, 4, 5, 6, 6])
    #expect(lines.map(\.id) == Array(0...7))
    #expect(lines.map(\.isEnding) == [false, false, false, false, false, false, false, true])
    #expect(lines[0].detail(locale: us) == "880 m long")
    #expect(lines[1].detail(locale: us) == "after 880 m · 47 km long")
    #expect(lines[2].detail(locale: us) == "after 48 km · 451 km long")
    #expect(lines[7].detail(locale: us) == "after 2,197 km")
    #expect(lines[7].lengthKm == nil)
}

@Test func aDropOnTheWaterAndWaterWithoutAName() {
    let j = journey([(nil, .stream, 3), ("Bear Lake", .lake, 12)], ending: .inlandBasin(name: "Bear Lake"))
    var stages = j.stages
    stages[0].context = .flowsInto("Bear Lake")
    let lines = Journey(origin: origin, stages: stages, terminus: j.terminus).directions
    #expect(
        lines.map(\.title) == [
            "Lands in a stream that flows into Bear Lake", "Enters Bear Lake", "Stays in Bear Lake, which has no outlet",
        ]
    )
    // Overland with nothing after it still reads.
    #expect(journey([(nil, .overland, 1)], ending: .unknown).directions.map(\.title) == [
        "Runs over land to the nearest water", "The mapped water ends here",
    ])
    #expect(journey([]).directions.isEmpty)
}

@Test func everyEndingHasALastLine() {
    #expect(Terminus.ocean(name: nil).arrival == "Reaches the sea")
    #expect(Terminus.ocean(name: "Hudson Bay").arrival == "Reaches Hudson Bay")
    #expect(Terminus.inlandBasin(name: nil).arrival == "Ends in a dry basin with no outlet")
    #expect(Terminus.inlandBasin(name: "Salton Sea").arrival == "Stays in the Salton Sea, which has no outlet")
}

@Test func theCursorJumpsToAStageAndStaysInRange() {
    var cursor = JourneyCursor(journey: journey([("A", .stream, 1), ("B", .river, 2), ("C", .river, 3)]))
    cursor.jump(to: 2)
    #expect(cursor.current?.name == "C")
    cursor.jump(to: 99)
    #expect(cursor.index == 2)
    cursor.jump(to: -4)
    #expect(cursor.index == 0)
    var empty = JourneyCursor(journey: journey([]))
    empty.jump(to: 3)
    #expect(empty.index == 0)
}
