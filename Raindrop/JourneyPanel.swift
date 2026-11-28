import RaindropCore
import SwiftUI

/// The card at the bottom of the globe: a hint, a wait, the journey or a failure.
struct JourneyPanel: View {
    let state: JourneyLoadState
    /// True for a moment after a tap that did not land on the Earth.
    var missedTap = false
    /// Drops a raindrop in the middle of the map, for people who cannot tap a spot on it.
    var dropAtCentre: () -> Void = {}
    /// The stage being shown, once a journey is loaded.
    var cursor: JourneyCursor?
    var nextStage: () -> Void = {}
    var previousStage: () -> Void = {}
    var showStage: (Int) -> Void = { _ in }
    var restart: () -> Void = {}
    let retry: () -> Void
    let reset: () -> Void

    var body: some View {
        switch state {
        case .idle:
            Text(missedTap ? "That tap missed the Earth. Tap on the globe." : "Tap anywhere to drop a raindrop")
                .font(.callout)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: .capsule)
                .accessibilityIdentifier(missedTap ? "hint-missed" : "hint")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Double tap to drop a raindrop in the middle of the map. Move the map to choose another place.")
                .accessibilityAction { dropAtCentre() }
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
            // A container of its own, so the identifier does not replace those of the views inside.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("journey-loading")
        case .loaded(let traced):
            if let cursor {
                StageSheet(
                    cursor: cursor, next: nextStage, previous: previousStage, show: showStage, restart: restart, reset: reset
                )
            } else {
                summary(traced.journey)
            }
        case .failed(_, let failure):
            card {
                if case .atSea = failure {
                    Image(systemName: "water.waves").foregroundStyle(.teal).accessibilityHidden(true)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                }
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
            // A container of its own, so the identifier does not replace those of the views inside.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("journey-failure")
        }
    }

    /// The journey in one line, for the moment before its first stage is shown.
    private func summary(_ journey: Journey) -> some View {
        card {
            Image(systemName: "drop.fill").foregroundStyle(.tint).accessibilityHidden(true)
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
        // A container of its own, so the identifier does not replace those of the views inside.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journey-summary")
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            content()
            Spacer(minLength: 8)
            Button("Reset", systemImage: "xmark", action: reset)
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("reset")
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
    }

    /// "5 stages · 4,153 km"
    static func detail(_ journey: Journey) -> String {
        let stages = journey.stages.count == 1 ? "1 stage" : "\(journey.stages.count) stages"
        return "\(stages) · \(Stage.lengthText(km: journey.totalLengthKm))"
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
