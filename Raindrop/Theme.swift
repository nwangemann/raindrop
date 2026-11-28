import RaindropCore
import SwiftUI

/// The app's look in one place. `docs/design.md` says why it is this way.
enum Theme {
    /// Fresh water: the drop, the journey's line, the main action.
    static let water = Color.accentColor
    /// Salt water: where a journey ends.
    static let sea = Color(red: 0.27, green: 0.83, blue: 0.78)
    /// Something went wrong.
    static let warning = Color(red: 1.0, green: 0.72, blue: 0.3)
    /// The night-sky blue that tints the glass and fills the splash.
    static let night = Color(red: 0.03, green: 0.09, blue: 0.17)

    static let cardRadius: CGFloat = 24
    static let cardPadding: CGFloat = 14
}

extension View {
    /// The setting for everything that floats over the map: always dark, like the sky around the globe.
    func mapChrome() -> some View {
        environment(\.colorScheme, .dark)
            .tint(Theme.water)
    }

    /// A panel of night-tinted glass with a hairline edge.
    func glass<S: InsettableShape>(in shape: S) -> some View {
        background {
            shape.fill(.ultraThinMaterial)
            shape.fill(Theme.night.opacity(0.55))
            shape.strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }

    func glassCard() -> some View {
        padding(Theme.cardPadding)
            .glass(in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    func glassCapsule() -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glass(in: Capsule())
    }
}

/// A round glass button holding one icon: Restart, Reset, About.
struct GlassIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(minWidth: 36, minHeight: 36)
            .background(.white.opacity(configuration.isPressed ? 0.28 : 0.14), in: .circle)
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(.circle)
    }
}

/// A capsule button with a word: filled with water for the way forward, glass for the rest.
struct StepButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(prominent ? Theme.night : .white)
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
            .background(
                prominent ? AnyShapeStyle(Theme.water) : AnyShapeStyle(.white.opacity(0.14)),
                in: .capsule
            )
            .brightness(configuration.isPressed ? 0.12 : 0)
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(.capsule)
    }
}

/// An icon on a soft tile of its own colour, at the head of a card or a row.
struct IconBadge: View {
    let symbol: String
    var colour = Theme.water

    var body: some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(colour)
            .frame(width: 34, height: 34)
            .background(colour.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension WaterBodyKind {
    /// The icon for this kind of water.
    var symbol: String {
        switch self {
        case .overland: "drop.fill"
        case .stream: "arrow.triangle.branch"
        case .river: "water.waves"
        case .lake: "drop.circle.fill"
        case .reservoir: "drop.circle"
        }
    }
}
