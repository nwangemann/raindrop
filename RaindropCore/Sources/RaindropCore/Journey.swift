/// What kind of water the drop is travelling through during a stage.
public enum WaterBodyKind: String, Sendable, Codable, CaseIterable {
    /// From the landing point to the first mapped channel.
    case overland
    case stream
    case river
    case lake
    case reservoir
}

/// Where a journey ends.
public enum Terminus: Hashable, Sendable, Codable {
    case ocean(name: String?)
    /// A basin with no outlet to the sea (for example the Great Basin or the Caspian).
    case inlandBasin(name: String?)
}

/// One leg of the journey: a single named (or unnamed) water body.
public struct Stage: Identifiable, Hashable, Sendable, Codable {
    public var id: Int
    public var name: String?
    public var kind: WaterBodyKind
    public var lengthKm: Double

    public init(id: Int, name: String?, kind: WaterBodyKind, lengthKm: Double) {
        self.id = id
        self.name = name
        self.kind = kind
        self.lengthKm = lengthKm
    }
}

/// The full path of a raindrop from where it lands to where it ends.
public struct Journey: Hashable, Sendable, Codable {
    public var origin: Coordinate
    public var stages: [Stage]
    public var terminus: Terminus

    public init(origin: Coordinate, stages: [Stage], terminus: Terminus) {
        self.origin = origin
        self.stages = stages
        self.terminus = terminus
    }

    public var totalLengthKm: Double {
        stages.reduce(0) { $0 + $1.lengthKm }
    }
}

/// Position within a journey. Moving past either end is a no-op, so the UI can
/// call `next()` and `previous()` freely.
public struct JourneyCursor: Hashable, Sendable {
    public let journey: Journey
    public private(set) var index = 0

    public init(journey: Journey) {
        self.journey = journey
    }

    public var current: Stage? {
        journey.stages.indices.contains(index) ? journey.stages[index] : nil
    }

    public var canGoBack: Bool { index > 0 }
    public var canGoForward: Bool { index < journey.stages.count - 1 }

    /// Distance travelled before the current stage begins.
    public var distanceBeforeKm: Double {
        journey.stages.prefix(index).reduce(0) { $0 + $1.lengthKm }
    }

    public mutating func next() {
        if canGoForward { index += 1 }
    }

    public mutating func previous() {
        if canGoBack { index -= 1 }
    }

    public mutating func restart() {
        index = 0
    }
}
