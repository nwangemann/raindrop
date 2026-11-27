import Foundation

/// Supplies decoded data files. Implementations fetch and cache; the tracer
/// asks for a file each time it needs one.
public protocol ReachFileSource: Sendable {
    /// The tile whose south-west corner is at these whole degrees, or nil if there is none.
    func tile(lon: Int, lat: Int) async throws -> ReachFile?
    /// The trunk (large rivers) of a source region.
    func trunk(region: Int) async throws -> ReachFile
}

/// Where a raindrop joins the river network.
public struct Landing: Sendable {
    public let reachID: Int64
    public let distanceKm: Double
    /// The tile that holds the reach; tracing starts from it.
    public let tile: ReachFile
    /// The headwater stream the drop landed on, when it is not the reach's main channel.
    public let branch: [QuantizedPoint]?
}

/// One reach along a traced path.
public struct TracedReach: Sendable {
    public let id: Int64
    public let order: Int
    public let lengthM: Int
    public let points: [QuantizedPoint]
    /// The reach's name, ready to show. In a lake it is the lake's name.
    public let name: String?
    /// True if the reach runs through a lake or reservoir.
    public let isInLake: Bool
    /// True if that lake is known to be a reservoir.
    public let isInReservoir: Bool
    /// How the journey ends; set at most on the last reach, and nil when not known.
    public let ending: ReachFile.Ending?
    /// The name of the sea the journey ends in; set at most on the last reach.
    public let endingName: String?
}

public enum TraceError: Error, Equatable {
    case noRiverData
    case reachNotFound(Int64)
    case cycle(Int64)
}

/// Finds where a drop lands and follows the water downstream, reading as few
/// files as it can: the point's tile, then the region's trunk of large rivers.
public struct RiverTracer: Sendable {
    /// Reaches of this stream order and above are in the trunk file.
    public static let trunkMinimumOrder = 6
    static let kmPerDegree = 111.195

    private let source: any ReachFileSource

    public init(source: any ReachFileSource) {
        self.source = source
    }

    /// The nearest stream to a point.
    ///
    /// A tile holds every reach that passes through it, so a neighbouring tile
    /// is read only when its edge is nearer than the best match so far.
    public func land(at point: Coordinate) async throws -> Landing {
        let homeLon = Int(point.longitude.rounded(.down))
        let homeLat = Int(point.latitude.rounded(.down))
        let cosLat = cos(point.latitude * .pi / 180)
        var best: Landing?

        let offsets = [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)]
        for (dx, dy) in offsets {
            let edgeLon = dx == 0 ? 0 : (dx < 0 ? point.longitude - Double(homeLon) : Double(homeLon + 1) - point.longitude)
            let edgeLat = dy == 0 ? 0 : (dy < 0 ? point.latitude - Double(homeLat) : Double(homeLat + 1) - point.latitude)
            let edgeKm = (edgeLon * cosLat).magnitude.hypotenuse(with: edgeLat) * Self.kmPerDegree
            if let best, edgeKm >= best.distanceKm { continue }
            guard let tile = try await source.tile(lon: homeLon + dx, lat: homeLat + dy) else { continue }

            for index in 0..<tile.count {
                let km = Self.distanceKm(from: point, to: tile.line(index), cosLat: cosLat)
                if best == nil || km < best!.distanceKm {
                    best = Landing(reachID: tile.ids[index], distanceKm: km, tile: tile, branch: nil)
                }
            }
            for branch in 0..<tile.branchCount {
                let line = tile.branchLine(branch)
                let km = Self.distanceKm(from: point, to: line, cosLat: cosLat)
                if best == nil || km < best!.distanceKm {
                    best = Landing(
                        reachID: tile.ids[tile.branchParents[branch]], distanceKm: km, tile: tile, branch: Array(line)
                    )
                }
            }
        }
        guard let best else { throw TraceError.noRiverData }
        return best
    }

    /// Follow the water from a landing to the end of the network.
    public func trace(from landing: Landing) async throws -> [TracedReach] {
        guard var position = landing.tile.index(of: landing.reachID) else {
            throw TraceError.reachNotFound(landing.reachID)
        }
        var file = landing.tile
        var path: [TracedReach] = []
        var seen = Set<Int64>()

        while true {
            let id = file.ids[position]
            guard seen.insert(id).inserted else { throw TraceError.cycle(id) }
            let line = Array(file.line(position))
            let next = file.downstream[position]
            path.append(
                TracedReach(
                    id: id, order: Int(file.orders[position]), lengthM: Int(file.lengthsM[position]), points: line,
                    name: file.name(position), isInLake: file.isInLake(position),
                    isInReservoir: file.isInReservoir(position),
                    ending: next == ReachFile.noDownstream ? file.ending(position) : nil,
                    endingName: next == ReachFile.noDownstream ? file.endingName(position) : nil
                )
            )
            if next == ReachFile.noDownstream { return path }
            guard let end = line.last else { throw TraceError.reachNotFound(next) }
            (file, position) = try await locate(next, after: position, in: file, endingAt: end)
        }
    }

    /// Find the file holding a downstream reach, cheapest source first.
    private func locate(
        _ id: Int64, after previous: Int, in current: ReachFile, endingAt end: QuantizedPoint
    ) async throws -> (ReachFile, Int) {
        // 1. The file we are already in, unless the reach is big enough for the trunk.
        let here = current.index(of: id)
        if let here, current.kind == .trunk || Int(current.orders[here]) < Self.trunkMinimumOrder {
            return (current, here)
        }
        // 2. The trunk of the region the last reach is in. Nearly every journey
        //    needs it, so it is tried before another tile.
        if let region = current.region(of: previous) {
            let trunk = try await source.trunk(region: region)
            if let position = trunk.index(of: id) { return (trunk, position) }
        }
        if let here { return (current, here) }
        // 3. The tile where the last reach ended, then its neighbours in case
        //    rounding moved the point across an edge.
        let units = Int32(QuantizedPoint.unitsPerDegree)
        let homeLon = Int((Double(end.x) / Double(units)).rounded(.down))
        let homeLat = Int((Double(end.y) / Double(units)).rounded(.down))
        for (dx, dy) in [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)] {
            if let tile = try await source.tile(lon: homeLon + dx, lat: homeLat + dy), let position = tile.index(of: id) {
                return (tile, position)
            }
        }
        throw TraceError.reachNotFound(id)
    }

    /// Distance from a point to a polyline, treating degrees as flat near the point.
    static func distanceKm(from point: Coordinate, to line: ArraySlice<QuantizedPoint>, cosLat: Double) -> Double {
        let scale = 1 / Double(QuantizedPoint.unitsPerDegree)
        func local(_ p: QuantizedPoint) -> (Double, Double) {
            ((Double(p.x) * scale - point.longitude) * cosLat, Double(p.y) * scale - point.latitude)
        }
        guard var a = line.first.map(local) else { return .infinity }
        var best = a.0 * a.0 + a.1 * a.1
        for p in line.dropFirst() {
            let b = local(p)
            let dx = b.0 - a.0
            let dy = b.1 - a.1
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared > 0 ? min(max(-(a.0 * dx + a.1 * dy) / lengthSquared, 0), 1) : 0
            let px = a.0 + t * dx
            let py = a.1 + t * dy
            best = min(best, px * px + py * py)
            a = b
        }
        return best.squareRoot() * kmPerDegree
    }
}

private extension Double {
    func hypotenuse(with other: Double) -> Double {
        (self * self + other * other).squareRoot()
    }
}
