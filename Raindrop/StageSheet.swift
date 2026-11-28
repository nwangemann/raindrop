import RaindropCore
import SwiftUI

/// The card for a loaded journey: the stage the drop is in, with buttons and a swipe to step through the stages.
struct StageSheet: View {
    let cursor: JourneyCursor
    let next: () -> Void
    let previous: () -> Void
    /// Go straight to the stage at an index.
    let show: (Int) -> Void
    /// Back to the first stage of the same journey.
    let restart: () -> Void
    let reset: () -> Void

    /// Which way the last step went, so the new stage slides in from that side.
    @State private var forward = true
    @State private var showingDirections = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if let stage = cursor.current {
                    stageText(stage)
                        .id(stage.id)
                        .transition(.push(from: forward ? .trailing : .leading))
                }
                Spacer(minLength: 8)
                // Always there; greyed at the first stage, where there is nothing to go back to.
                Button("Restart", systemImage: "backward.end.fill") {
                    forward = false
                    withAnimation(.snappy) { restart() }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .disabled(!cursor.canGoBack)
                .accessibilityIdentifier("restart")
                Button("Reset", systemImage: "xmark", action: reset)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("reset")
            }
            StageProgressBar(before: cursor.shareBefore, current: cursor.shareOfCurrent)
            HStack {
                Button("Previous", systemImage: "chevron.left") { step(forward: false) }
                    .disabled(!cursor.canGoBack)
                    .accessibilityIdentifier("stage-previous")
                Spacer()
                Text(cursor.positionText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("stage-position")
                Spacer()
                Button("Next", systemImage: "chevron.right") { step(forward: true) }
                    .labelStyle(TrailingIconLabelStyle())
                    .disabled(!cursor.canGoForward)
                    .accessibilityIdentifier("stage-next")
            }
            .buttonStyle(.bordered)
            // How the journey ends; tapping it opens the whole journey as directions.
            Button {
                showingDirections = true
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cursor.journey.terminus.summary)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .accessibilityIdentifier("journey-ending")
                        Text(JourneyPanel.detail(cursor.journey))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .accessibilityIdentifier("journey-detail")
                    }
                    Spacer(minLength: 8)
                    Label("Directions", systemImage: "list.bullet")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.tint)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("directions-open")
        }
        .sheet(isPresented: $showingDirections) {
            DirectionsList(cursor: cursor) { index in
                forward = index >= cursor.index
                withAnimation(.snappy) { show(index) }
            }
            .presentationDetents([.medium, .large])
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .clipShape(.rect(cornerRadius: 16))
        .contentShape(.rect(cornerRadius: 16))
        // A sideways swipe anywhere on the card steps like the buttons do.
        .gesture(
            DragGesture(minimumDistance: 24).onEnded { drag in
                let across = drag.translation.width
                guard abs(across) > 40, abs(across) > abs(drag.translation.height) * 1.5 else { return }
                step(forward: across < 0)
            }
        )
        // A container of its own, so the identifier does not replace those of the views inside.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stage-sheet")
    }

    private func stageText(_ stage: Stage) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: stage.kind == .overland ? "drop.fill" : "water.waves")
                .foregroundStyle(.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(stage.title)
                    .font(.headline)
                    .accessibilityIdentifier("stage-title")
                Text(stage.detailText())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("stage-detail")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func step(forward: Bool) {
        guard forward ? cursor.canGoForward : cursor.canGoBack else { return }
        self.forward = forward
        withAnimation(.snappy) { forward ? next() : previous() }
    }
}

/// How far along the journey the drop is: what is behind it, the stage it is in, and what is left.
private struct StageProgressBar: View {
    let before: Double
    let current: Double

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            // Even a stage that is a sliver of the journey stays visible.
            let currentWidth = max(width * current, 6)
            let beforeWidth = min(width * before, width - currentWidth)
            ZStack(alignment: .leading) {
                Capsule().fill(.tint.opacity(0.18))
                Capsule().fill(.tint.opacity(0.45)).frame(width: beforeWidth + currentWidth)
                Capsule().fill(.tint).frame(width: currentWidth).offset(x: beforeWidth)
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("Progress along the journey")
        .accessibilityValue("\(Int(((before + current) * 100).rounded())) percent")
        .accessibilityIdentifier("stage-progress")
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon
        }
    }
}

#Preview {
    let journey = Journey(
        origin: Coordinate(latitude: 39.74, longitude: -104.99),
        stages: [
            Stage(id: 0, name: nil, kind: .overland, lengthKm: 0.4),
            Stage(id: 1, name: "South Platte River", kind: .river, lengthKm: 600),
            Stage(id: 2, name: "Mississippi River", kind: .river, lengthKm: 1900),
        ],
        terminus: .ocean(name: "Gulf of Mexico")
    )
    StageSheet(cursor: JourneyCursor(journey: journey), next: {}, previous: {}, show: { _ in }, restart: {}, reset: {})
        .padding()
}
