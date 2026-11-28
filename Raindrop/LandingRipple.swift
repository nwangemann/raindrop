import SwiftUI

/// The splash where the raindrop lands: rings spreading out and fading, once.
struct LandingRipple: View {
    /// How long the splash plays, in seconds.
    static let duration = 1.1

    @State private var spread = false

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .stroke(.white.opacity(0.9), lineWidth: 2)
                    .frame(width: 120, height: 120)
                    .scaleEffect(spread ? 1 : 0.05)
                    .opacity(spread ? 0 : 1)
                    .animation(.easeOut(duration: 0.8).delay(Double(ring) * 0.15), value: spread)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { spread = true }
    }
}

#Preview {
    LandingRipple().background(.blue)
}
