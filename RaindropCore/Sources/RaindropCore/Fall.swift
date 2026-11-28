import Foundation

/// The camera's dive from where it is down to the raindrop's landing point.
///
/// Zooming feels even when the distance shrinks by the same *factor* each moment, so the fall is
/// planned on the logarithm of the distance: slow at first, gathering speed like something
/// falling, and easing off just above the ground. The pace is held to what the map's imagery
/// can keep up with.
public struct Fall: Equatable, Sendable {
    public struct Keyframe: Equatable, Sendable {
        /// Camera distance from the ground at the end of this piece, in metres.
        public var distance: Double
        /// How long this piece takes, in seconds.
        public var duration: Double
    }

    /// How high above the drop the camera stops, in metres.
    public static let landingDistance = 4_000.0
    static let shortest = 0.9
    static let longest = 4.0
    static let pieces = 16

    /// The whole fall, in seconds.
    public let duration: Double
    /// How long the camera takes to get straight above the drop, in seconds. The rest is straight down.
    public let approach: Double
    public let keyframes: [Keyframe]

    /// A camera already lower than the landing height stays at its height and only moves over the drop.
    public init(fromDistance start: Double) {
        let start = start.isFinite && start > 0 ? start : Self.landingDistance
        let end = min(start, Self.landingDistance)
        let octaves = log2(start / end)
        // From the whole globe (nearly 13 octaves) the fall takes the longest time.
        duration = min(max(Self.longest * octaves / 12.5, Self.shortest), Self.longest)
        approach = duration * 0.45
        let piece = duration / Double(Self.pieces)
        keyframes = (1...Self.pieces).map { index in
            let progress = Self.progress(Double(index) / Double(Self.pieces))
            return Keyframe(distance: start * pow(end / start, progress), duration: piece)
        }
    }

    /// How much of the zoom is done after a share of the time: 0 to 1, slow start, soft landing.
    static func progress(_ time: Double) -> Double {
        let t = min(max(time, 0), 1)
        // Kept gentle on purpose: a steeper middle outruns the map's imagery, which then shows blank ground.
        return t * t * (3 - 2 * t)
    }
}
