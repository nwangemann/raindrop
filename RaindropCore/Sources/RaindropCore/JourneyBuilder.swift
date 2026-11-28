import Foundation

extension Journey {
    /// A landing nearer the stream than this has no overland stage.
    static let minimumOverlandKm = 0.05
    /// River stretches adding up to less than this between two pieces of one
    /// lake are taken as part of the lake: lake outlines often come in pieces.
    static let sameLakeGapKm = 10.0
    /// A lake piece without a name, shorter than this and touching a named lake, is part of that lake.
    static let lakeSliverKm = 5.0
    /// Without a name that says otherwise, a channel of this stream order or above is a river.
    static let riverMinimumOrder = 5

    /// Turn a traced path into the stages a person reads: one per water body.
    ///
    /// Reaches are grouped by name and by whether they run through a lake, then tidied:
    /// - a stretch without a name directly below a named river, at the same
    ///   stream order, is still that river (no larger river has joined);
    /// - what lies between two pieces of one named lake is that lake, unless it
    ///   is a real stretch of river; so is a sliver of lake without a name at
    ///   either end of a named lake. A long lake stretch without a name stays
    ///   separate: it may be another lake.
    ///
    /// What still has no name gets a `context` so it can be described
    /// ("a tributary of the Colorado River").
    public init(origin: Coordinate, landing: Landing, path: [TracedReach]) {
        var legs: [Leg] = []
        // The drop joins its first stream part-way along; what lies upstream of that point is not
        // part of the journey, so it is not counted in the first stage's length (nor drawn).
        if let branch = landing.branch {
            let whole = Self.lengthM(of: branch)
            legs.append(Leg(branchLengthM: whole * (1 - Self.shareUpstream(of: branch, from: origin))))
        }
        for (index, reach) in path.enumerated() {
            if let last = legs.last, last.name == reach.name, last.isInLake == reach.isInLake {
                legs[legs.count - 1].append(reach, at: index)
            } else {
                legs.append(Leg(reach, at: index))
            }
        }

        if landing.branch == nil, let first = path.first, !legs.isEmpty {
            legs[0].lengthM -= Double(first.lengthM) * Self.shareUpstream(of: first.points, from: origin)
        }

        Self.continueRivers(&legs)
        Self.joinLakePieces(&legs)
        legs = Self.merged(legs)

        var stages: [Stage] = []
        if landing.distanceKm >= Self.minimumOverlandKm {
            stages.append(Stage(id: 0, name: nil, kind: .overland, lengthKm: landing.distanceKm))
        }
        for (index, leg) in legs.enumerated() {
            stages.append(
                Stage(
                    id: stages.count, name: leg.name, kind: leg.kind, lengthKm: leg.lengthM / 1000,
                    context: leg.name == nil ? Self.context(of: index, in: legs) : nil,
                    reaches: leg.reaches, startsOnBranch: leg.startsOnBranch
                )
            )
        }

        let terminus: Terminus
        switch path.last?.ending {
        case .inlandLake: terminus = .inlandBasin(name: legs.last.flatMap { $0.isInLake ? $0.name : nil })
        case .dryBasin: terminus = .inlandBasin(name: nil)
        case .ocean: terminus = .ocean(name: path.last?.endingName)
        case nil: terminus = .unknown
        }
        self.init(origin: origin, stages: stages, terminus: terminus)
    }

    /// A run of reaches that will become one stage.
    struct Leg {
        var name: String?
        var isInLake: Bool
        var isReservoir: Bool
        var lengthM: Double
        var reaches: Range<Int>
        var startsOnBranch = false
        var firstOrder: Int
        var lastOrder: Int
        var highestOrder: Int

        /// True while the leg holds only the landing's headwater stream.
        var isBranchOnly: Bool { startsOnBranch && reaches.isEmpty }

        init(branchLengthM: Double) {
            (name, isInLake, isReservoir, lengthM, reaches) = (nil, false, false, branchLengthM, 0..<0)
            (firstOrder, lastOrder, highestOrder) = (1, 1, 1)
            startsOnBranch = true
        }

        init(_ reach: TracedReach, at index: Int) {
            (name, isInLake, isReservoir) = (reach.name, reach.isInLake, reach.isInReservoir)
            (lengthM, reaches) = (Double(reach.lengthM), index..<index + 1)
            (firstOrder, lastOrder, highestOrder) = (reach.order, reach.order, reach.order)
        }

        mutating func append(_ reach: TracedReach, at index: Int) {
            if reaches.isEmpty { firstOrder = reach.order }
            lengthM += Double(reach.lengthM)
            reaches = (reaches.isEmpty ? index : reaches.lowerBound)..<index + 1
            lastOrder = reach.order
            highestOrder = max(highestOrder, reach.order)
            isReservoir = isReservoir || reach.isInReservoir
        }

        mutating func append(_ other: Leg) {
            lengthM += other.lengthM
            reaches = (reaches.isEmpty ? other.reaches.lowerBound : reaches.lowerBound)..<other.reaches.upperBound
            lastOrder = other.lastOrder
            highestOrder = max(highestOrder, other.highestOrder)
            isReservoir = isReservoir || other.isReservoir
        }

        var kind: WaterBodyKind {
            if isInLake { return isReservoir ? .reservoir : .lake }
            let words = Set((name ?? "").split(separator: " ").map { $0.lowercased() })
            if !words.isDisjoint(with: ["river", "rio", "río"]) { return .river }
            if !words.isDisjoint(with: ["creek", "brook", "wash", "fork", "branch", "run", "arroyo", "stream"]) {
                return .stream
            }
            return highestOrder >= Journey.riverMinimumOrder ? .river : .stream
        }
    }

    /// A river keeps its name through a stretch without one, as long as the stream order has not risen.
    private static func continueRivers(_ legs: inout [Leg]) {
        for index in legs.indices where legs[index].name == nil && !legs[index].isInLake && !legs[index].reaches.isEmpty {
            guard let river = legs[..<index].last(where: { !$0.isInLake }), let name = river.name,
                river.lastOrder == legs[index].firstOrder
            else { continue }
            legs[index].name = name
        }
    }

    private static func joinLakePieces(_ legs: inout [Leg]) {
        func adopt(_ index: Int, from lake: Int) {
            legs[index].name = legs[lake].name
            legs[index].isInLake = true
            legs[index].isReservoir = legs[lake].isReservoir
        }
        // Whatever lies between two pieces of one lake is that lake, unless it is a real stretch of river.
        for first in legs.indices where legs[first].isInLake && legs[first].name != nil {
            var riverM = 0.0
            var next = first + 1
            while next < legs.count, legs[next].name == nil || !legs[next].isInLake {
                if !legs[next].isInLake { riverM += legs[next].lengthM }
                next += 1
            }
            guard next < legs.count, next > first + 1, legs[next].name == legs[first].name,
                riverM < sameLakeGapKm * 1000
            else { continue }
            for between in (first + 1)..<next { adopt(between, from: first) }
        }
        // A sliver without a name at either end of a named lake.
        for index in legs.indices
        where legs[index].isInLake && legs[index].name == nil && legs[index].lengthM < lakeSliverKm * 1000 {
            for neighbour in [index - 1, index + 1]
            where legs.indices.contains(neighbour) && legs[neighbour].isInLake && legs[neighbour].name != nil {
                adopt(index, from: neighbour)
                break
            }
        }
    }

    private static func merged(_ legs: [Leg]) -> [Leg] {
        var result: [Leg] = []
        for leg in legs {
            if let last = result.last, last.name == leg.name, last.isInLake == leg.isInLake {
                result[result.count - 1].append(leg)
            } else {
                result.append(leg)
            }
        }
        return result
    }

    private static func context(of index: Int, in legs: [Leg]) -> StageContext? {
        if legs[index].isInLake {
            // The river just above the lake if it has a name, else the one just below.
            let above = legs[..<index].last { !$0.isInLake }?.name
            let below = legs[(index + 1)...].first { !$0.isInLake }?.name
            return (above ?? below).map { .on($0) }
        }
        guard let next = legs[(index + 1)...].first(where: { $0.name != nil }), let name = next.name else { return nil }
        return next.isInLake ? .flowsInto(name) : .tributaryOf(name)
    }

    /// Length of a line in metres, treating degrees as flat near it.
    /// The share of a line's length, 0 to 1, that lies upstream of the point on it nearest to `origin`.
    static func shareUpstream(of line: [QuantizedPoint], from origin: Coordinate) -> Double {
        let whole = lengthM(of: line.map(\.coordinate))
        guard whole > 0 else { return 0 }
        let rest = lengthM(of: JourneyLine.cut(line.map(\.coordinate), nearest: origin))
        return min(max(1 - rest / whole, 0), 1)
    }

    static func lengthM(of line: [QuantizedPoint]) -> Double {
        lengthM(of: line.map(\.coordinate))
    }

    static func lengthM(of line: [Coordinate]) -> Double {
        var total = 0.0
        for (start, end) in zip(line, line.dropFirst()) {
            let dx = (end.longitude - start.longitude) * cos(start.latitude * .pi / 180)
            let dy = end.latitude - start.latitude
            total += (dx * dx + dy * dy).squareRoot() * RiverTracer.kmPerDegree * 1000
        }
        return total
    }
}
