import RaindropCore
import SwiftUI

/// The whole journey as a list of directions. Tapping a line goes to its stage.
struct DirectionsList: View {
    let cursor: JourneyCursor
    let show: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                List(cursor.journey.directions) { line in
                    Button {
                        show(line.stageIndex)
                        dismiss()
                    } label: {
                        row(line)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(isCurrent(line) ? Color.accentColor.opacity(0.12) : nil)
                    .accessibilityIdentifier("direction-\(line.id)")
                    .accessibilityAddTraits(isCurrent(line) ? .isSelected : [])
                    .id(line.id)
                }
                .listStyle(.plain)
                .onAppear { scroll.scrollTo(cursor.index, anchor: .center) }
            }
            .navigationTitle("Directions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("directions-done")
                }
            }
        }
        // A container of its own, so the identifier does not replace those of the views inside.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("directions")
    }

    private func row(_ line: Direction) -> some View {
        HStack(alignment: .top, spacing: 12) {
            IconBadge(
                symbol: line.isEnding ? "flag.checkered" : line.id == 0 ? "drop.fill" : "arrow.turn.down.right",
                colour: line.isEnding ? Theme.sea : Theme.water
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(line.title)
                    .font(.body.weight(isCurrent(line) ? .semibold : .regular))
                Text(line.detail())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    /// The line for the stage being shown; the ending is never the current line.
    private func isCurrent(_ line: Direction) -> Bool {
        !line.isEnding && line.stageIndex == cursor.index
    }
}
