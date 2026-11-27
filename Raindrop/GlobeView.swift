import MapKit
import RaindropCore
import SwiftUI

/// The globe. Tap anywhere to place the raindrop and follow it; Reset clears it.
struct GlobeView: View {
    private static let home = MapCameraPosition.camera(
        MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: 20, longitude: -40),
            distance: 30_000_000
        )
    )

    @State private var position = GlobeView.home
    @State private var model = JourneyModel(source: DataConfig.makeSource())

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                if let drop = model.state.origin {
                    Marker("Raindrop", systemImage: "drop.fill", coordinate: drop.clLocation)
                        .tint(Color.accentColor)
                }
            }
            .mapStyle(.hybrid(elevation: .realistic))
            .onTapGesture { point in
                guard let tapped = proxy.convert(point, from: .local) else { return }
                withAnimation { model.drop(at: Coordinate(tapped)) }
            }
        }
        .accessibilityIdentifier("globe")
        .safeAreaInset(edge: .bottom) {
            JourneyPanel(
                state: model.state,
                retry: { model.retry() },
                reset: {
                    withAnimation {
                        model.reset()
                        position = GlobeView.home
                    }
                }
            )
            .padding(.horizontal)
            .padding(.bottom, 8)
            .animation(.default, value: panelKey)
        }
    }

    /// Changes when the panel shows a different kind of thing, to animate the swap.
    private var panelKey: Int {
        switch model.state {
        case .idle: 0
        case .loading: 1
        case .loaded: 2
        case .failed: 3
        }
    }
}

extension Coordinate {
    init(_ location: CLLocationCoordinate2D) {
        self.init(latitude: location.latitude, longitude: location.longitude)
    }

    var clLocation: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

#Preview {
    GlobeView()
}
