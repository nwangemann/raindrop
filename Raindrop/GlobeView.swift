import MapKit
import RaindropCore
import SwiftUI

/// The globe. Tap anywhere to place the raindrop; Reset clears it.
struct GlobeView: View {
    private static let home = MapCameraPosition.camera(
        MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: 20, longitude: -40),
            distance: 30_000_000
        )
    )

    @State private var position = GlobeView.home
    @State private var drop: Coordinate?

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                if let drop {
                    Marker("Raindrop", systemImage: "drop.fill", coordinate: drop.clLocation)
                        .tint(Color.accentColor)
                }
            }
            .mapStyle(.hybrid(elevation: .realistic))
            .onTapGesture { point in
                guard let tapped = proxy.convert(point, from: .local) else { return }
                withAnimation { drop = Coordinate(tapped) }
            }
        }
        .accessibilityIdentifier("globe")
        .safeAreaInset(edge: .bottom) {
            controls
                .padding(.horizontal)
                .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var controls: some View {
        if let drop {
            HStack {
                Label(drop.formatted, systemImage: "drop.fill")
                    .font(.callout.monospacedDigit())
                    .accessibilityIdentifier("drop-coordinate")
                Spacer()
                Button("Reset", systemImage: "arrow.counterclockwise") {
                    withAnimation {
                        self.drop = nil
                        position = GlobeView.home
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("reset")
            }
            .padding(12)
            .background(.regularMaterial, in: .rect(cornerRadius: 16))
        } else {
            Text("Tap anywhere to drop a raindrop")
                .font(.callout)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: .capsule)
                .accessibilityIdentifier("hint")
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
