import RaindropCore
import SwiftUI

/// The card at the bottom of the globe: a hint, a wait, the journey or a failure.
struct JourneyPanel: View {
    let state: JourneyLoadState
    /// The stage being shown, once a journey is loaded.
    var cursor: JourneyCursor?
    var nextStage: () -> Void = {}
    var previousStage: () -> Void = {}
    let retry: () -> Void
    let reset: () -> Void

    var body: some View {
        switch state {
        case .idle:
            Text("Tap anywhere to drop a raindrop")
                .font(.callout)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: .capsule)
                .accessibilityIdentifier("hint")
        case .loading(let origin):
            card {
                ProgressView()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Following the water…").font(.headline)
                    Text(origin.formatted)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("drop-coordinate")
                }
            }
            .accessibilityIdentifier("journey-loading")
        case .loaded(let traced):
            if let cursor {
                StageSheet(cursor: cursor, next: nextStage, previous: previousStage, reset: reset)
            } else {
                summary(traced.journey)
            }
        case .failed(_, let failure):
            card {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 6) {
                    Text(failure.title)
                        .font(.headline)
                        .accessibilityIdentifier("journey-failure-title")
                    Text(failure.message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if failure.canRetry {
                        Button("Try again", systemImage: "arrow.clockwise", action: retry)
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("retry")
                    }
                }
            }
            .accessibilityIdentifier("journey-failure")
        }
    }

    /// The journey in one line, for the moment before its first stage is shown.
    private func summary(_ journey: Journey) -> some View {
        card {
            Image(systemName: "drop.fill").foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(journey.terminus.summary)
                    .font(.headline)
                    .accessibilityIdentifier("journey-ending")
                Text(Self.detail(journey))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("journey-detail")
            }
        }
        .accessibilityIdentifier("journey-summary")
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            content()
            Spacer(minLength: 8)
            Button("Reset", systemImage: "arrow.counterclockwise", action: reset)
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("reset")
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
    }

    /// "Starts in the South Platte River · 5 stages · 4,153 km"
    static func detail(_ journey: Journey) -> String {
        let stages = journey.stages.count == 1 ? "1 stage" : "\(journey.stages.count) stages"
        let km = journey.totalLengthKm.formatted(.number.precision(.fractionLength(0)))
        let first = journey.stages.first { $0.kind != .overland }?.phrase
        return [first.map { "Starts in \($0)" }, stages, "\(km) km"].compactMap { $0 }.joined(separator: " · ")
    }
}

#Preview {
    VStack {
        JourneyPanel(state: .idle, retry: {}, reset: {})
        JourneyPanel(state: .loading(Coordinate(latitude: 39.74, longitude: -104.99)), retry: {}, reset: {})
        JourneyPanel(state: .failed(Coordinate(latitude: 0, longitude: 0), .offline), retry: {}, reset: {})
    }
    .padding()
}
