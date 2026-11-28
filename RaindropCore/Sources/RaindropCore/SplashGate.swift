/// Decides when the splash may go: once the map is ready, but never in a flash and never forever.
///
/// Times are seconds since the splash appeared.
public struct SplashGate: Equatable, Sendable {
    /// The splash stays at least this long, so it does not flicker past.
    public let minimum: Double
    /// The splash goes after this long whatever happens, so a map that never reports cannot trap the user.
    public let maximum: Double
    /// When the map said it had drawn, if it has.
    public private(set) var readyAt: Double?

    public init(minimum: Double = 0.6, maximum: Double = 4) {
        self.minimum = minimum
        self.maximum = max(maximum, minimum)
    }

    /// The map has drawn. Only the first report counts.
    public mutating func mapReady(at time: Double) {
        if readyAt == nil { readyAt = max(time, 0) }
    }

    /// When to dismiss the splash, as far as is known now. Without a report this is the latest time.
    public var dismissAt: Double {
        min(max(readyAt ?? maximum, minimum), maximum)
    }

    public func shouldDismiss(at time: Double) -> Bool {
        time >= dismissAt
    }
}
