import Foundation
import Observation

/// What is at a point that has no river data.
public enum SeaAnswer: Equatable, Sendable {
    /// Open sea, with its name when known ("North Atlantic Ocean").
    case sea(name: String?)
    /// A lake or other inland water, with its name.
    case lake(name: String)
    case land
    /// The lookup could not say.
    case unknown
}

/// Says whether a point is at sea. The app answers with the system's place lookup.
public protocol SeaLookup: Sendable {
    func sea(at point: Coordinate) async -> SeaAnswer
}

/// Why a journey could not be shown, in terms a person can act on.
public enum JourneyFailure: Error, Equatable, Sendable {
    /// The river data could not be reached.
    case offline
    /// The server answered, but not with the data.
    case server
    /// There is no river data near the point, and nothing says whether it is sea or land.
    case noRivers
    /// The point is in the sea: the drop has nowhere further to go.
    case atSea(name: String?)
    /// The point is on land, but its rivers are not in the data yet.
    case unmapped
    /// The point is in a lake that is not in the data yet.
    case unmappedLake(name: String)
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
        case .atSea: "Already at sea"
        case .unmapped, .unmappedLake: "No rivers mapped here yet"
        case .badData: "This journey can't be followed"
        }
    }

    public var message: String {
        switch self {
        case .offline: "Check your connection and try again."
        case .server: "The server didn't send the data. Try again in a moment."
        case .noRivers: "This spot is at sea, or its rivers aren't mapped yet. Try a point on land."
        case .atSea(let name):
            "This drop landed in \(name.map(Self.withArticle) ?? "the sea"), where every journey ends. Try a point on land."
        case .unmapped: "This is land, but its rivers aren't in the map data yet. Try another point."
        case .unmappedLake(let name):
            "This drop landed in \(name), which isn't in the map data yet. Try another point."
        case .badData: "The river data for this spot couldn't be read. Try again, or try another point."
        }
    }

    /// True if trying the same point again could work.
    public var canRetry: Bool {
        switch self {
        case .offline, .server, .badData: true
        case .noRivers, .atSea, .unmapped, .unmappedLake: false
        }
    }

    /// "the North Atlantic Ocean"; a name that brings its own article keeps it.
    static func withArticle(_ name: String) -> String {
        name.lowercased().hasPrefix("the ") ? "the " + name.dropFirst(4) : "the \(name)"
    }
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

/// A short-lived offer to take back a Restart or a Reset.
public struct UndoOffer: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        /// The journey went back to its first stage.
        case restart
        /// The journey was cleared.
        case reset
    }

    /// How long the offer stays on screen.
    public static let lifetime: Duration = .seconds(6)

    public let action: Action
    /// Different for every offer, so the screen can time each one on its own.
    public let id: Int

    public init(action: Action, id: Int) {
        self.action = action
        self.id = id
    }

    /// What just happened, in a few words.
    public var message: String {
        switch action {
        case .restart: "Back at the start"
        case .reset: "Journey cleared"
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

    /// Set after a Restart or a Reset that lost something; `undo()` puts it back.
    /// Any other action (a new drop, a step, a jump) withdraws it.
    public private(set) var undoOffer: UndoOffer?
    /// What `undo()` puts back: the journey, if Reset cleared it, and the stage it was at.
    private var undone: (journey: TracedJourney?, stage: Int)?
    private var offers = 0

    private let tracer: RiverTracer
    private var task: Task<Void, Never>?
    /// Counts drops, so a slow answer for an earlier drop never replaces a later one.
    private var generation = 0

    private let seas: (any SeaLookup)?

    /// How long the last drop took from the tap to a journey or a failure, in seconds:
    /// fetching what was not cached, decoding, tracing and building the stages.
    public private(set) var lastLoadSeconds: Double?

    /// `seas` is asked only when a point has no river data, to tell the sea from land that is not mapped.
    public init(source: any ReachFileSource, seas: (any SeaLookup)? = nil) {
        tracer = RiverTracer(source: source)
        self.seas = seas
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

    /// Clear the drop. A loaded journey can be brought back with `undo()`.
    public func reset() {
        task?.cancel()
        task = nil
        generation += 1
        if case .loaded(let traced) = state, let cursor {
            offer(.reset, restoring: (traced, cursor.index))
        } else {
            withdrawUndo()
        }
        state = .idle
    }

    /// Step to the next stage. Does nothing at the last stage or without a journey.
    public func nextStage() {
        withdrawUndo()
        cursor?.next()
    }

    /// Step to the stage before. Does nothing at the first stage or without a journey.
    public func previousStage() {
        withdrawUndo()
        cursor?.previous()
    }

    /// Go straight to a stage of the loaded journey.
    public func showStage(_ index: Int) {
        withdrawUndo()
        cursor?.jump(to: index)
    }

    /// True when Restart would change anything: a journey is loaded and past its first stage.
    public var canRestart: Bool { cursor?.canGoBack ?? false }

    /// Back to the first stage of the same journey. `undo()` returns to the stage it left.
    public func restartJourney() {
        guard let stage = cursor?.index, stage > 0 else { return }
        offer(.restart, restoring: (nil, stage))
        cursor?.restart()
    }

    /// Take back the last Restart or Reset, while its offer stands.
    public func undo() {
        guard let undone else { return }
        withdrawUndo()
        if let journey = undone.journey { state = .loaded(journey) }
        cursor?.jump(to: undone.stage)
    }

    /// The offer's time is up. An `id` that is not the current offer's does nothing,
    /// so a timer for an earlier offer never removes a later one.
    public func dismissUndo(_ id: Int) {
        if undoOffer?.id == id { withdrawUndo() }
    }

    private func offer(_ action: UndoOffer.Action, restoring undone: (journey: TracedJourney?, stage: Int)) {
        offers += 1
        self.undone = undone
        undoOffer = UndoOffer(action: action, id: offers)
    }

    private func withdrawUndo() {
        undone = nil
        undoOffer = nil
    }

    /// What the map should show for the current stage.
    public var focus: StageFocus? {
        guard case .loaded(let traced) = state, let cursor else { return nil }
        return traced.focus(onStage: cursor.index)
    }

    /// Follow a drop and wait for the outcome. `drop(at:)` runs this in a task.
    public func load(at origin: Coordinate) async {
        generation += 1
        let mine = generation
        withdrawUndo()
        state = .loading(origin)
        let began = ContinuousClock.now
        let outcome: JourneyLoadState
        do {
            outcome = .loaded(try await Self.trace(origin, with: tracer))
        } catch {
            var failure = JourneyFailure(error)
            if failure == .noRivers, let seas {
                switch await seas.sea(at: origin) {
                case .sea(let name): failure = .atSea(name: name)
                case .lake(let name): failure = .unmappedLake(name: name)
                case .land: failure = .unmapped
                case .unknown: break
                }
            }
            outcome = .failed(origin, failure)
        }
        if mine == generation {
            lastLoadSeconds = (ContinuousClock.now - began) / .seconds(1)
            state = outcome
        }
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
