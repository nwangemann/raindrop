import RaindropCore
import SwiftUI

/// Hosts the globe and covers it with the splash until the map has drawn,
/// so the user never sees an empty screen.
struct RootView: View {
    @State private var showSplash = true
    @State private var gate = SplashGate()
    private let appeared = ContinuousClock.now

    var body: some View {
        ZStack {
            GlobeView(onMapReady: mapReady)

            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        // One rounded face throughout: friendlier than the default, and close to the shape of a drop.
        .fontDesign(.rounded)
        // The app lives in the night sky around the globe, whatever the system setting.
        .preferredColorScheme(.dark)
        .tint(Theme.water)
        .task {
            // Whatever the map does, the splash goes at the gate's latest time.
            await dismiss(after: gate.dismissAt)
        }
    }

    private var elapsed: Double {
        (ContinuousClock.now - appeared) / .seconds(1)
    }

    private func mapReady() {
        guard gate.readyAt == nil else { return }
        gate.mapReady(at: elapsed)
        let time = gate.dismissAt
        Task { await dismiss(after: time) }
    }

    private func dismiss(after time: Double) async {
        let wait = time - elapsed
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        guard showSplash, gate.shouldDismiss(at: elapsed) else { return }
        withAnimation(.easeOut(duration: 0.5)) { showSplash = false }
    }
}

#Preview {
    RootView()
}
