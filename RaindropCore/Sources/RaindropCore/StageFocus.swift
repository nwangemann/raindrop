import Foundation

/// What the map shows for one stage of a journey: where to point the camera and which
/// stretches of the line to pick out.
public struct StageFocus: Equatable, Sendable {
    /// How much wider than the stage the camera's view is.
    static let padding = 1.5
    /// The camera never shows less than this many degrees (about 2 km), however short the stage.
    static let minimumSpan = 0.02

    /// The stage's stretch of the line, as indices into `JourneyLine.points`. Nil for the overland
    /// stage, which runs from the drop to the start of the line.
    public let current: ClosedRange<Int>?
    /// The line from its start to where the stage begins: the water already travelled. Nil when
    /// the stage is the first on the line.
    public let travelled: ClosedRange<Int>?
    /// The box the camera should show: the stage with room around it.
    public let region: GeoBounds
}

extension GeoBounds {
    /// The same box made wider around its centre, and never smaller than a minimum in degrees.
    public func padded(by factor: Double, minimumSpan: Double) -> GeoBounds {
        let middle = center
        let latitude = max(latitudeSpan * factor, minimumSpan) / 2
        let longitude = max(longitudeSpan * factor, minimumSpan) / 2
        return GeoBounds(
            south: max(middle.latitude - latitude, -90), west: middle.longitude - longitude,
            north: min(middle.latitude + latitude, 90), east: middle.longitude + longitude
        )
    }
}

extension TracedJourney {
    /// The straight hop from where the drop landed to the water it runs into; nil when it landed on the water.
    public var overland: [Coordinate]? {
        guard journey.stages.first?.kind == .overland, let water = line.points.first else { return nil }
        return [journey.origin, water]
    }

    /// What to show for the stage at an index; nil when there is no such stage.
    public func focus(onStage index: Int) -> StageFocus? {
        guard journey.stages.indices.contains(index) else { return nil }
        let stage = journey.stages[index]
        if let range = line.pointRange(of: stage), let box = GeoBounds(around: line.points[range]) {
            return StageFocus(
                current: range,
                travelled: range.lowerBound > 0 ? 0...range.lowerBound : nil,
                region: box.padded(by: StageFocus.padding, minimumSpan: StageFocus.minimumSpan)
            )
        }
        // Overland, or a line that does not know its stages: look at the drop and where it meets the water.
        let box = GeoBounds(around: overland ?? [journey.origin]) ?? GeoBounds(around: [journey.origin])!
        return StageFocus(
            current: nil, travelled: nil,
            region: box.padded(by: StageFocus.padding, minimumSpan: StageFocus.minimumSpan)
        )
    }
}

extension WaterBodyKind {
    /// The kind as a word for the screen.
    public var label: String {
        switch self {
        case .overland: "Over land"
        case .stream: "Stream"
        case .river: "River"
        case .lake: "Lake"
        case .reservoir: "Reservoir"
        }
    }
}

extension Stage {
    /// The line under the title: "River · 628 km", or for the hop to the water "80 m to the nearest water".
    public func detailText(locale: Locale = .current) -> String {
        kind == .overland
            ? "\(lengthText(locale: locale)) to the nearest water"
            : "\(kind.label) · \(lengthText(locale: locale))"
    }

    /// The stage's length for the screen: "80 m", "4.2 km", "1,480 km".
    public func lengthText(locale: Locale = .current) -> String {
        Self.lengthText(km: lengthKm, locale: locale)
    }

    public static func lengthText(km: Double, locale: Locale = .current) -> String {
        let km = km.isFinite ? max(km, 0) : 0
        if km < 0.995 {
            // To the nearest 10 m, but never "0 m" for something that has a length.
            let metres = max((km * 100).rounded() * 10, km > 0 ? 10 : 0)
            return "\(metres.formatted(.number.precision(.fractionLength(0)).locale(locale))) m"
        }
        let digits = km < 9.95 ? 1 : 0
        return "\(km.formatted(.number.precision(.fractionLength(digits)).locale(locale))) km"
    }
}

extension JourneyCursor {
    /// "Stage 2 of 5"
    public var positionText: String {
        "Stage \(index + 1) of \(journey.stages.count)"
    }

    /// The share of the whole journey travelled before the current stage, 0 to 1.
    public var shareBefore: Double {
        let total = journey.totalLengthKm
        return total > 0 ? min(distanceBeforeKm / total, 1) : 0
    }

    /// The share of the whole journey the current stage covers, 0 to 1.
    public var shareOfCurrent: Double {
        let total = journey.totalLengthKm
        return total > 0 ? min((current?.lengthKm ?? 0) / total, 1) : 0
    }
}
