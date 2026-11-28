import Foundation

/// A box of latitudes and longitudes around a line.
public struct GeoBounds: Hashable, Sendable {
    public var south: Double
    public var west: Double
    public var north: Double
    public var east: Double

    public var center: Coordinate {
        Coordinate(latitude: (south + north) / 2, longitude: (west + east) / 2)
    }
    /// The smallest box around some points; nil when there are none.
    public init?(around points: some Sequence<Coordinate>) {
        var iterator = points.makeIterator()
        guard let first = iterator.next() else { return nil }
        self.init(south: first.latitude, west: first.longitude, north: first.latitude, east: first.longitude)
        while let point = iterator.next() {
            south = min(south, point.latitude)
            north = max(north, point.latitude)
            west = min(west, point.longitude)
            east = max(east, point.longitude)
        }
    }

    public init(south: Double, west: Double, north: Double, east: Double) {
        (self.south, self.west, self.north, self.east) = (south, west, north, east)
    }

    public var latitudeSpan: Double { north - south }
    public var longitudeSpan: Double { east - west }

    /// The longer side, in kilometres.
    public var extentKm: Double {
        let cosLat = cos(center.latitude * .pi / 180)
        return max(latitudeSpan, longitudeSpan * cosLat) * RiverTracer.kmPerDegree
    }
}

/// The path of a journey as one line for the map, with coarser copies for when
/// the whole path is in view: a continent-long river needs far fewer points on
/// a globe than at street level.
///
/// Not handled yet: a path that crosses the 180th meridian.
public struct JourneyLine: Sendable {
    /// Coarser copies are made with these tolerances, and only where they save points.
    static let tolerancesKm = [0.2, 1, 5, 25]
    /// A copy is fine to show while its tolerance is below this share of what is in view: about
    /// two points on a phone screen, under half the width the line is drawn at. Finer than that
    /// and a meandering river's bends, each smaller than the line is wide, smear into a thick band.
    static let toleranceShareOfView = 1.0 / 200

    /// Every point, from where the drop meets water to the end.
    public let points: [Coordinate]
    public let bounds: GeoBounds?
    /// Simplified copies, finest first. `indices` says which of `points` each copy keeps.
    let levels: [(toleranceKm: Double, indices: [Int], points: [Coordinate])]
    /// The index in `points` where the landing branch ends and the first reach begins; 0 without a branch.
    let branchEnd: Int
    /// For each reach of the path, the index in `points` of its last point.
    let reachEnds: [Int]

    /// Join a landing branch and the traced reaches into one line. Reaches share their end points; those are kept once.
    ///
    /// With an `origin`, the line starts where the drop meets the water: the stream it landed on
    /// (the branch, or else the first reach) is cut at the point nearest the origin, and what lies
    /// upstream of that is left out.
    public init(branch: [QuantizedPoint]?, path: [TracedReach], from origin: Coordinate? = nil) {
        var pieces: [[Coordinate]] = path.map { $0.points.map(\.coordinate) }
        var points: [Coordinate] = branch?.map(\.coordinate) ?? []
        if let origin {
            if branch != nil {
                points = Self.cut(points, nearest: origin)
            } else if !pieces.isEmpty {
                pieces[0] = Self.cut(pieces[0], nearest: origin)
            }
        }
        let branchEnd = max(points.count - 1, 0)
        var reachEnds: [Int] = []
        reachEnds.reserveCapacity(pieces.count)
        for piece in pieces {
            for point in piece where point != points.last {
                points.append(point)
            }
            reachEnds.append(max(points.count - 1, 0))
        }
        self.init(points: points, branchEnd: branchEnd, reachEnds: reachEnds)
    }

    /// A line from the point on it nearest to somewhere, onwards. Flat geometry: the line is a few kilometres long.
    static func cut(_ line: [Coordinate], nearest origin: Coordinate) -> [Coordinate] {
        guard line.count > 1 else { return line }
        let cosLat = cos(origin.latitude * .pi / 180)
        var best = (distance: Double.infinity, segment: 0, share: 0.0)
        for index in 0..<line.count - 1 {
            let (a, b) = (line[index], line[index + 1])
            let bx = (b.longitude - a.longitude) * cosLat
            let by = b.latitude - a.latitude
            let px = (origin.longitude - a.longitude) * cosLat
            let py = origin.latitude - a.latitude
            let lengthSquared = bx * bx + by * by
            let share = lengthSquared > 0 ? min(max((px * bx + py * by) / lengthSquared, 0), 1) : 0
            let dx = px - share * bx
            let dy = py - share * by
            let distance = dx * dx + dy * dy
            if distance < best.distance { best = (distance, index, share) }
        }
        let (a, b) = (line[best.segment], line[best.segment + 1])
        let start = Coordinate(
            latitude: a.latitude + (b.latitude - a.latitude) * best.share,
            longitude: a.longitude + (b.longitude - a.longitude) * best.share
        )
        let rest = line[(best.segment + 1)...]
        return start == rest.first ? Array(rest) : [start] + rest
    }

    public init(points: [Coordinate]) {
        self.init(points: points, branchEnd: 0, reachEnds: [])
    }

    private init(points: [Coordinate], branchEnd: Int, reachEnds: [Int]) {
        self.points = points
        self.branchEnd = branchEnd
        self.reachEnds = reachEnds
        bounds = GeoBounds(around: points)

        var levels: [(Double, [Int], [Coordinate])] = []
        var finest = points
        var finestIndices = Array(points.indices)
        for tolerance in Self.tolerancesKm {
            // Each copy is made from the one before: faster, and the error stays within the two tolerances added.
            let kept = Self.simplifiedIndices(finest, toleranceKm: tolerance)
            if kept.count < finest.count {
                finest = kept.map { finest[$0] }
                finestIndices = kept.map { finestIndices[$0] }
                levels.append((tolerance, finestIndices, finest))
            }
        }
        self.levels = levels
    }

    /// The points to draw when about this many kilometres are in view across the screen.
    public func points(forVisibleKm visibleKm: Double) -> [Coordinate] {
        let allowed = visibleKm * Self.toleranceShareOfView
        return levels.last { $0.toleranceKm <= allowed }?.points ?? points
    }

    /// A stretch of the line, as detailed as `points(forVisibleKm:)` would draw it.
    /// `range` counts in `points`; both of its ends are always kept, so stretches drawn one after another meet.
    public func points(in range: ClosedRange<Int>, forVisibleKm visibleKm: Double) -> [Coordinate] {
        guard !points.isEmpty else { return [] }
        let range = range.clamped(to: 0...points.count - 1)
        let allowed = visibleKm * Self.toleranceShareOfView
        guard let level = levels.last(where: { $0.toleranceKm <= allowed }) else { return Array(points[range]) }
        // The first kept point at or after the start of the stretch.
        var low = 0
        var high = level.indices.count
        while low < high {
            let middle = (low + high) / 2
            if level.indices[middle] < range.lowerBound { low = middle + 1 } else { high = middle }
        }
        var result: [Coordinate] = []
        if low == level.indices.count || level.indices[low] != range.lowerBound { result.append(points[range.lowerBound]) }
        var last = range.lowerBound
        while low < level.indices.count, level.indices[low] <= range.upperBound {
            result.append(level.points[low])
            last = level.indices[low]
            low += 1
        }
        if last != range.upperBound { result.append(points[range.upperBound]) }
        return result
    }

    /// Where a stage runs along the line, as indices into `points`. Nil for the overland stage, which
    /// comes before the line starts, and for a line that was not built from the journey's path.
    public func pointRange(of stage: Stage) -> ClosedRange<Int>? {
        guard stage.kind != .overland, !points.isEmpty else { return nil }
        guard stage.reaches.upperBound <= reachEnds.count else { return nil }
        let start: Int
        if stage.startsOnBranch || stage.reaches.lowerBound == 0 {
            start = stage.startsOnBranch ? 0 : branchEnd
        } else {
            start = reachEnds[stage.reaches.lowerBound - 1]
        }
        let end = stage.reaches.isEmpty ? branchEnd : reachEnds[stage.reaches.upperBound - 1]
        return start <= end ? start...end : nil
    }

    /// The points to draw when the whole line is in view.
    public var overview: [Coordinate] {
        points(forVisibleKm: bounds?.extentKm ?? 0)
    }

    /// Douglas–Peucker: drop every point nearer than the tolerance to the line through the points kept.
    static func simplify(_ points: [Coordinate], toleranceKm: Double) -> [Coordinate] {
        simplifiedIndices(points, toleranceKm: toleranceKm).map { points[$0] }
    }

    /// The indices of the points Douglas–Peucker keeps.
    static func simplifiedIndices(_ points: [Coordinate], toleranceKm: Double) -> [Int] {
        guard points.count > 2 else { return Array(points.indices) }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        while let (first, last) = stack.popLast() {
            guard last > first + 1 else { continue }
            let a = points[first]
            let b = points[last]
            // Flat geometry around the segment's start is close enough at these sizes.
            let cosLat = cos(a.latitude * .pi / 180)
            let bx = (b.longitude - a.longitude) * cosLat
            let by = b.latitude - a.latitude
            let lengthSquared = bx * bx + by * by
            var worst = 0.0
            var worstIndex = first
            for index in (first + 1)..<last {
                let px = (points[index].longitude - a.longitude) * cosLat
                let py = points[index].latitude - a.latitude
                let t = lengthSquared > 0 ? min(max((px * bx + py * by) / lengthSquared, 0), 1) : 0
                let dx = px - t * bx
                let dy = py - t * by
                let distance = dx * dx + dy * dy
                if distance > worst {
                    worst = distance
                    worstIndex = index
                }
            }
            if worst.squareRoot() * RiverTracer.kmPerDegree > toleranceKm {
                keep[worstIndex] = true
                stack.append((first, worstIndex))
                stack.append((worstIndex, last))
            }
        }
        return keep.indices.filter { keep[$0] }
    }
}
