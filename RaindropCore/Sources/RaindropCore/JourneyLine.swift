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
    /// A copy is fine to show while its tolerance is below this share of what is in view
    /// (about a third of a point on a phone screen).
    static let toleranceShareOfView = 1.0 / 1200

    /// Every point, from where the drop meets water to the end.
    public let points: [Coordinate]
    public let bounds: GeoBounds?
    /// Simplified copies, finest first.
    let levels: [(toleranceKm: Double, points: [Coordinate])]

    /// Join a landing branch and the traced reaches into one line. Reaches share their end points; those are kept once.
    public init(branch: [QuantizedPoint]?, path: [TracedReach]) {
        var quantized: [QuantizedPoint] = branch ?? []
        for reach in path {
            for point in reach.points where point != quantized.last {
                quantized.append(point)
            }
        }
        self.init(points: quantized.map(\.coordinate))
    }

    public init(points: [Coordinate]) {
        self.points = points
        guard let first = points.first else {
            bounds = nil
            levels = []
            return
        }
        var box = GeoBounds(south: first.latitude, west: first.longitude, north: first.latitude, east: first.longitude)
        for point in points {
            box.south = min(box.south, point.latitude)
            box.north = max(box.north, point.latitude)
            box.west = min(box.west, point.longitude)
            box.east = max(box.east, point.longitude)
        }
        bounds = box

        var levels: [(Double, [Coordinate])] = []
        var finest = points
        for tolerance in Self.tolerancesKm {
            // Each copy is made from the one before: faster, and the error stays within the two tolerances added.
            let simplified = Self.simplify(finest, toleranceKm: tolerance)
            if simplified.count < finest.count {
                levels.append((tolerance, simplified))
                finest = simplified
            }
        }
        self.levels = levels
    }

    /// The points to draw when about this many kilometres are in view across the screen.
    public func points(forVisibleKm visibleKm: Double) -> [Coordinate] {
        let allowed = visibleKm * Self.toleranceShareOfView
        return levels.last { $0.toleranceKm <= allowed }?.points ?? points
    }

    /// The points to draw when the whole line is in view.
    public var overview: [Coordinate] {
        points(forVisibleKm: bounds?.extentKm ?? 0)
    }

    /// Douglas–Peucker: drop every point nearer than the tolerance to the line through the points kept.
    static func simplify(_ points: [Coordinate], toleranceKm: Double) -> [Coordinate] {
        guard points.count > 2 else { return points }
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
        return zip(points, keep).compactMap { $1 ? $0 : nil }
    }
}
