/// A point on the screen, in points.
public struct ScreenPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: ScreenPoint) -> Double {
        ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
    }
}

/// Finds the place on the map that is really under a tap.
///
/// On the globe the map's own screen-to-coordinate conversion behaves as if the map were flat:
/// it is exact at the middle of the screen and tens of points out towards the edge of the globe.
/// What the map *draws* is right, though. So the caller converts an aim point, lets the map draw
/// an invisible mark at the result, and reports where the mark appeared. Each report moves the aim
/// to cancel the remaining error, learning as it goes how the mark follows the aim, until the mark
/// sits under the finger.
///
///     var refinement = TapRefinement(tap: tap)
///     // place the mark at convert(refinement.aim), then for each settled position:
///     switch refinement.observe(drawn: position) {
///     case .aim(let next): // move the mark to convert(next)
///     case .accept:        // the mark's coordinate is the tapped place
///     case .reject:        // nothing on the Earth is under the tap
///     }
public struct TapRefinement: Sendable {
    public enum Step: Equatable, Sendable {
        /// Convert this point instead and report where the mark is drawn then.
        case aim(ScreenPoint)
        /// The mark is under the tap.
        case accept
        /// The mark cannot be brought under the tap: the tap is off the Earth.
        case reject
    }

    /// A mark this close to the tap is good enough, in points.
    public static let tolerance = 0.75
    /// What is still accepted when the steps run out, in points.
    public static let looseTolerance = 2.0
    public static let maxSteps = 10

    public let tap: ScreenPoint
    public private(set) var aim: ScreenPoint
    public private(set) var steps = 0

    private var previousAim: ScreenPoint?
    private var previousDrawn: ScreenPoint?
    /// Estimate of how the mark moves when the aim moves: rows (xx, xy) and (yx, yy).
    /// Towards the edge of the globe this is far from the identity, and not the same in every direction.
    private var xx = 1.0, xy = 0.0, yx = 0.0, yy = 1.0

    /// The longest single move of the aim, in points; keeps one bad estimate from throwing it far away.
    private static let longestMove = 200.0

    public init(tap: ScreenPoint) {
        self.tap = tap
        self.aim = tap
    }

    /// Takes where the mark for the current `aim` was drawn and says what to do next.
    public mutating func observe(drawn: ScreenPoint) -> Step {
        let error = drawn.distance(to: tap)
        if error <= Self.tolerance { return .accept }
        guard steps < Self.maxSteps else {
            return error <= Self.looseTolerance ? .accept : .reject
        }

        if let previousAim, let previousDrawn {
            let ax = aim.x - previousAim.x, ay = aim.y - previousAim.y
            let dx = drawn.x - previousDrawn.x, dy = drawn.y - previousDrawn.y
            let moved = ax * ax + ay * ay
            if moved > 0 {
                // A mark that stays put while the aim moves is at the edge of the globe or hidden behind it.
                guard dx * dx + dy * dy > 0.0025 * moved else { return .reject }
                // Broyden's update: make the estimate agree with the move just seen.
                let rx = (dx - (xx * ax + xy * ay)) / moved
                let ry = (dy - (yx * ax + yy * ay)) / moved
                xx += rx * ax
                xy += rx * ay
                yx += ry * ax
                yy += ry * ay
            }
        }

        let determinant = xx * yy - xy * yx
        guard abs(determinant) > 0.01 else { return .reject }
        let ex = tap.x - drawn.x, ey = tap.y - drawn.y
        var moveX = (yy * ex - xy * ey) / determinant
        var moveY = (xx * ey - yx * ex) / determinant
        let length = (moveX * moveX + moveY * moveY).squareRoot()
        if length > Self.longestMove {
            moveX *= Self.longestMove / length
            moveY *= Self.longestMove / length
        }

        previousAim = aim
        previousDrawn = drawn
        aim = ScreenPoint(x: aim.x + moveX, y: aim.y + moveY)
        steps += 1
        return .aim(aim)
    }
}
