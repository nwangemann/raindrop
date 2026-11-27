import SwiftUI

/// Hosts the globe and covers it with the splash until the first frame is ready,
/// so the user never sees an empty screen.
struct RootView: View {
    @State private var showSplash = true

    var body: some View {
        ZStack {
            GlobeView()

            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.easeOut(duration: 0.5)) {
                showSplash = false
            }
        }
    }
}

#Preview {
    RootView()
}
