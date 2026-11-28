import Foundation
import Observation

/// Why a journey could not be shown, in terms a person can act on.
public enum JourneyFailure: Error, Equatable, Sendable {
    /// The river data could not be reached.
    case offline
    /// The server answered, but not with the data.
    case server
    /// There is no river data near the point: open sea, or a place not covered yet.
    case noRivers
    /// The data arrived but could not be read or followed.
    case badData

    public init(_ error: any Error) {
        switch error {
        case let failure as JourneyFailure: self = failure
        case ReachFileFetchError.offline: self = .offline
        case ReachFileFetchError.server: self = .server
        case is URLError: self = .offline
        case TraceError.noRiverData: self = .noRivers
        default: self = .badData
        }
    }

    public var title: String {
        switch self {
        case .offline: "Can't reach the river data"
        case .server: "The river data isn't available"
        case .noRivers: "No rivers here"
        case .badData: "This journey can't be followed"
        }
    }

    public var message: String {
        switch self {
        case .offline: "Check your connection and try again."
        case .server: "The server didn't send the data. Try again in a moment."
        case .noRivers: "This spot is at sea, or its rivers aren't mapped yet. Try a point on land."
        case .badData: "The river data for this spot couldn't be read. Try again, or try another point."
        }
    }

    /// True if trying the same point again could work.
    public var canRetry: Bool { self != .noRivers }
}

/// A journey with the traced path it was built from; stages index into `path`.
public struct TracedJourney: Sendable {
    public let journey: Journey
    /// The headwater stream the drop landed on, upstream to downstream, when it is not a reach's main channel.
    public let branch: [QuantizedPoint]?
    public let path: [TracedReach]
    /// The path as one line for the map, from where the drop meets the water to the end.
    public let line: JourneyLine

    public init(journey: Journey, branch: [QuantizedPoint]?, path: [TracedReach]) {
        self.journey = journey
        self.branch = branch
        self.path = path
        line = JourneyLine(branch: branch, path: path, from: journey.origin)
    }
}

/// What the screen shows for the current drop. There is a case for every moment, so no wait is blank.
public enum JourneyLoadState: Sendable {
    /// No drop placed.
    case idle
    case loading(Coordinate)
    case loaded(TracedJourney)
    case failed(Coordinate, JourneyFailure)

    /// Where the drop is, if one is placed.
    public var origin: Coordinate? {
        switch self {
        case .idle: nil
        case .loading(let origin), .failed(let origin, _): origin
        case .loaded(let traced): traced.journey.origin
        }
    }
}

/// Follows a drop from a point and publishes the state to show.
@MainActor
@Observable
public final class JourneyModel {
    public private(set) var state: JourneyLoadState = .idle {
        didSet {
            // A journey that has just loaded starts at its first stage; anything else has no stage.
            if case .loaded(let traced) = state {
                cursor = JourneyCursor(journey: traced.journey)
            } else {
                cursor = nil
            }
        }
    }
    /// Which stage of the loaded journey is being shown; nil while no journey is loaded.
    public private(set) var cursor: JourneyCursor?

    private let tracer: RiverTracer
    private var task: Task<Void, Never>?
    /// Counts drops, so a slow answer for an earlier drop never replaces a later one.
    private var generation = 0

    public init(source: any ReachFileSource) {
        tracer = RiverTracer(source: source)
    }

    /// Place the drop and start following it. Replaces any drop before it.
    public func drop(at origin: Coordinate) {
        task?.cancel()
        task = Task { await load(at: origin) }
    }

    /// Follow the same drop again after a failure.
    public func retry() {
        if case .failed(let origin, _) = state { drop(at: origin) }
    }

    /// Clear the drop.
    public func reset() {
        task?.cancel()
        task = nil
        generation += 1
        state = .idle
    }

    /// Step to the next stage. Does nothing at the last stage or without a journey.
    public func nextStage() { cursor?.next() }

    /// Step to the stage before. Does nothing at the first stage or without a journey.
    public func previousStage() { cursor?.previous() }

    /// Go straight to a stage of the loaded journey.
    public func showStage(_ index: Int) { cursor?.jump(to: index) }

    /// Back to the first stage of the same journey.
    public func restartJourney() { cursor?.restart() }

    /// What the map should show for the current stage.
    public var focus: StageFocus? {
        guard case .loaded(let traced) = state, let cursor else { return nil }
        return traced.focus(onStage: cursor.index)
    }

    /// Follow a drop and wait for the outcome. `drop(at:)` runs this in a task.
    public func load(at origin: Coordinate) async {
        generation += 1
        let mine = generation
        state = .loading(origin)
        let outcome: JourneyLoadState
        do {
            outcome = .loaded(try await Self.trace(origin, with: tracer))
        } catch {
            outcome = .failed(origin, JourneyFailure(error))
        }
        if mine == generation { state = outcome }
    }

    /// Runs off the main actor: decoding and tracing are the heavy part.
    private nonisolated static func trace(_ origin: Coordinate, with tracer: RiverTracer) async throws -> TracedJourney {
        let landing = try await tracer.land(at: origin)
        let path = try await tracer.trace(from: landing)
        return TracedJourney(
            journey: Journey(origin: origin, landing: landing, path: path), branch: landing.branch, path: path
        )
    }
}

extension Terminus {
    /// A short label for the end of the journey on the map: "Gulf of Mexico".
    public var label: String {
        switch self {
        case .ocean(let name): name ?? "The sea"
        case .inlandBasin(let name): name ?? "Dry basin"
        case .unknown: "End of the mapped water"
        }
    }

    /// One line on how the journey ends: "Ends in the Gulf of Mexico".
    public var summary: String {
        switch self {
        case .ocean(let name?): "Ends in \(Stage.withArticle(name))"
        case .ocean(nil): "Ends in the sea"
        case .inlandBasin(let name?): "Ends in \(Stage.withArticle(name)), which has no outlet"
        case .inlandBasin(nil): "Ends in a dry basin with no outlet"
        case .unknown: "The end of this journey isn't mapped"
        }
    }
}
