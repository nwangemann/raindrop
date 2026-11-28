import SwiftUI

/// Matches the launch screen colour, so launch → splash → globe has no flash.
struct SplashView: View {
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.splashBackground.ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "drop.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.tint)
                    .scaleEffect(pulse ? 1.08 : 0.94)
                    .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)

                Text("Raindrop")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(.white)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Raindrop is loading")
        .accessibilityIdentifier("splash")
        // The drop holds still for people who have asked for less motion.
        .onAppear { pulse = !reduceMotion }
    }
}

#Preview {
    SplashView()
}
