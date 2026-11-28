import RaindropCore
import SwiftUI

/// What the app is, what to keep in mind, and whose data it uses.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(AboutText.summary)
                        .accessibilityIdentifier("about-summary")
                }
                Section("Good to know") {
                    ForEach(AboutText.caveats, id: \.self) { Text($0) }
                }
                Section {
                    ForEach(AboutText.credits) { credit in
                        Link(destination: credit.url) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(credit.name)
                                    .font(.headline)
                                    .foregroundStyle(.tint)
                                Text(credit.use)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                Text(credit.licence)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .multilineTextAlignment(.leading)
                        }
                        // Plain, so the lines keep their own colours and only the name looks like a link.
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isLink)
                        .accessibilityHint("Opens the website")
                        .accessibilityIdentifier("credit-\(credit.name)")
                    }
                } header: {
                    Text("Data and credits")
                } footer: {
                    Text(Self.version)
                }
            }
            .navigationTitle("About Raindrop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("about-done")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("about")
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        return "Raindrop \(version)"
    }
}

#Preview {
    AboutView()
}
