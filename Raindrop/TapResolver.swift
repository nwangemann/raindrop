import CoreGraphics
import Observation
import RaindropCore

/// Turns a tap on the map into the coordinate that is really under the finger.
///
/// The map's own conversion is only exact in the middle of the screen once the globe is in view
/// (see `TapRefinement`). The resolver keeps an invisible mark on the map, moves it to each
/// candidate coordinate, and watches where the map draws it until it sits under the tap.
@MainActor
@Observable
final class TapResolver {
    struct Resolution: Equatable {
        var tap: CGPoint
        /// Nil when nothing on the Earth is under the tap.
        var coordinate: Coordinate?
        var steps: Int
        /// How far the mark ended from the tap, in points.
        var offset: Double?
        var took: Duration
    }

    /// Where the invisible mark sits now. The map view reads this.
    private(set) var mark: Coordinate
    /// The last finished tap; shown by the debug readout.
    private(set) var last: Resolution?

    @ObservationIgnored private var drawn: CGPoint?
    @ObservationIgnored private var refinement: TapRefinement?
    @ObservationIgnored private var convert: ((CGPoint) -> Coordinate?)?
    @ObservationIgnored private var finish: ((Coordinate?) -> Void)?
    @ObservationIgnored private var settle: Task<Void, Never>?
    @ObservationIgnored private var began = ContinuousClock.now

    /// How long the map gets to move the mark before its position is read.
    private static let firstWait = Duration.milliseconds(150)
    /// How long the mark must stay still to count as settled.
    private static let quietWait = Duration.milliseconds(40)

    init(mark: Coordinate) {
        self.mark = mark
    }

    /// Starts resolving a tap. `convert` is the map's own screen-to-coordinate conversion, in the
    /// same coordinate space as `point` and `markDrawn(at:)`. `finish` gets the coordinate, or nil
    /// for a tap that is not on the Earth.
    func tapped(at point: CGPoint, convert: @escaping (CGPoint) -> Coordinate?, finish: @escaping (Coordinate?) -> Void) {
        self.convert = convert
        self.finish = finish
        let start = TapRefinement(tap: ScreenPoint(x: point.x, y: point.y))
        refinement = start
        began = .now
        move(to: start.aim)
    }

    /// The map drew the mark here. Called on every change, also while the camera moves.
    func markDrawn(at point: CGPoint) {
        drawn = point
        if refinement != nil { wait(Self.quietWait) }
    }

    private func move(to aim: ScreenPoint) {
        guard let coordinate = convert?(CGPoint(x: aim.x, y: aim.y)) else { return end(accepted: false) }
        mark = coordinate
        wait(Self.firstWait)
    }

    private func wait(_ duration: Duration) {
        settle?.cancel()
        settle = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.settled()
        }
    }

    private func settled() {
        guard var current = refinement else { return }
        // No position at all means the map never drew the mark.
        guard let drawn else { return end(accepted: false) }
        let step = current.observe(drawn: ScreenPoint(x: drawn.x, y: drawn.y))
        refinement = current
        switch step {
        case .aim(let next): move(to: next)
        case .accept: end(accepted: true)
        case .reject: end(accepted: false)
        }
    }

    private func end(accepted: Bool) {
        settle?.cancel()
        guard let finished = refinement else { return }
        let tap = CGPoint(x: finished.tap.x, y: finished.tap.y)
        last = Resolution(
            tap: tap,
            coordinate: accepted ? mark : nil,
            steps: finished.steps,
            offset: drawn.map { hypot($0.x - tap.x, $0.y - tap.y) },
            took: .now - began
        )
        let done = finish
        refinement = nil
        convert = nil
        finish = nil
        done?(accepted ? mark : nil)
    }
}
