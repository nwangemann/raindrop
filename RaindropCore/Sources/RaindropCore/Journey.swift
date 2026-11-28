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
    /// The data does not say how the journey ends.
    case unknown
}

/// What is known about a water body that has no name of its own.
public enum StageContext: Hashable, Sendable, Codable {
    /// A stream or river that leads to this named river or stream.
    case tributaryOf(String)
    /// A stream or river that leads to this named lake.
    case flowsInto(String)
    /// A lake on this named river.
    case on(String)
}

/// One leg of the journey: a single named (or unnamed) water body.
public struct Stage: Identifiable, Hashable, Sendable, Codable {
    public var id: Int
    public var name: String?
    public var kind: WaterBodyKind
    public var lengthKm: Double
    /// For a water body without a name: the named water it belongs with.
    public var context: StageContext?
    /// The reaches of the traced path that make up this stage. Empty for the overland stage.
    public var reaches: Range<Int>
    /// True if the stage begins along the headwater stream the drop landed on, before its first reach.
    public var startsOnBranch: Bool

    public init(
        id: Int, name: String?, kind: WaterBodyKind, lengthKm: Double, context: StageContext? = nil,
        reaches: Range<Int> = 0..<0, startsOnBranch: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.lengthKm = lengthKm
        self.context = context
        self.reaches = reaches
        self.startsOnBranch = startsOnBranch
    }

    /// What to call the stage: its name, or a description built from what is known.
    public var title: String {
        if let name { return name }
        switch (kind, context) {
        case (.overland, _): return "Over land"
        case (.lake, .on(let river)), (.reservoir, .on(let river)): return "A lake on \(Self.withArticle(river))"
        case (.lake, _): return "An unnamed lake"
        case (.reservoir, _): return "An unnamed reservoir"
        case (_, .tributaryOf(let river)): return "A tributary of \(Self.withArticle(river))"
        case (.river, .flowsInto(let lake)): return "A river that flows into \(Self.withArticle(lake))"
        case (_, .flowsInto(let lake)): return "A stream that flows into \(Self.withArticle(lake))"
        case (.river, _): return "An unnamed river"
        default: return "An unnamed stream"
        }
    }

    /// The title as it reads inside a sentence: "the Canadian River", "Cherry Creek",
    /// "a tributary of the Platte River".
    public var phrase: String {
        if let name { return Self.withArticle(name) }
        return title.prefix(1).lowercased() + title.dropFirst()
    }

    /// "the Colorado River", "the Salton Sea", "the Rio Grande", "the Gulf of Mexico"; but "Cherry Creek" and "Lake Powell".
    static func withArticle(_ name: String) -> String {
        let words = name.split(separator: " ").map { $0.lowercased() }
        let takesArticle =
            ["river", "sea", "ocean", "gulf", "canal"].contains(words.last ?? "")
            || ["rio", "río"].contains(words.first ?? "")
            // "the Gulf of Mexico", "the Bay of Fundy"; but "Hudson Bay".
            || (words.count > 2 && words[1] == "of" && ["gulf", "sea", "bay", "strait"].contains(words[0]))
        return takesArticle ? "the \(name)" : name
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

    /// Go straight to a stage. An index past either end goes to that end.
    public mutating func jump(to stage: Int) {
        guard !journey.stages.isEmpty else { return }
        index = min(max(stage, 0), journey.stages.count - 1)
    }

    public mutating func restart() {
        index = 0
    }
}
