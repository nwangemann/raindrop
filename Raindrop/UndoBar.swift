import RaindropCore
import SwiftUI

/// Shown for a few seconds after Restart or Reset: what happened, and a button that takes it back.
struct UndoBar: View {
    let offer: UndoOffer
    let undo: () -> Void
    /// The offer's time is up.
    let expire: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(offer.message)
                .font(.callout)
                .foregroundStyle(.white)
                .accessibilityIdentifier("undo-message")
            Button("Undo", systemImage: "arrow.uturn.backward", action: undo)
                .font(.callout.weight(.semibold))
                .accessibilityIdentifier("undo")
        }
        .glassCapsule()
        // A container of its own, so the identifier does not replace those of the views inside.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("undo-bar")
        .task(id: offer.id) {
            try? await Task.sleep(for: UndoOffer.lifetime)
            if !Task.isCancelled { expire() }
        }
    }
}

#Preview {
    VStack {
        UndoBar(offer: UndoOffer(action: .restart, id: 1), undo: {}, expire: {})
        UndoBar(offer: UndoOffer(action: .reset, id: 2), undo: {}, expire: {})
    }
    .padding()
}
