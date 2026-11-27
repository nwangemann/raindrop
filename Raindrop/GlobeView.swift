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
    private static let wholeGlobeKm = 20_000.0

    /// Roughly how many kilometres the map shows across its shorter side.
    @State private var visibleKm = GlobeView.wholeGlobeKm
    @State private var model = JourneyModel(source: DataConfig.makeSource())

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                if case .loaded(let traced) = model.state {
                    // A pale casing under the line keeps it readable over dark and light imagery alike.
                    let line = traced.line.points(forVisibleKm: visibleKm).map(\.clLocation)
                    MapPolyline(coordinates: line)
                        .stroke(.white.opacity(0.85), style: Self.stroke(width: 6))
                    MapPolyline(coordinates: line)
                        .stroke(Color.accentColor, style: Self.stroke(width: 3.5))
                    if let end = traced.line.points.last {
                        Marker(traced.journey.terminus.label, systemImage: "water.waves", coordinate: end.clLocation)
                            .tint(.teal)
                    }
                }
                if let drop = model.state.origin {
                    Marker("Raindrop", systemImage: "drop.fill", coordinate: drop.clLocation)
                        .tint(Color.accentColor)
                }
            }
            .mapStyle(.hybrid(elevation: .realistic))
            .onMapCameraChange(frequency: .onEnd) { context in
                // What is in view decides how detailed a copy of the line is drawn.
                let span = context.region.span
                let km = min(span.latitudeDelta, span.longitudeDelta) * 111
                visibleKm = km.isFinite && km > 0 ? km : GlobeView.wholeGlobeKm
            }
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
        .onChange(of: panelKey) {
            if case .loaded(let traced) = model.state { showWhole(traced.line) }
        }
    }

    /// Fly the camera to where the whole path is in view, with some room around it.
    private func showWhole(_ line: JourneyLine) {
        guard let bounds = line.bounds else { return }
        let region = MKCoordinateRegion(
            center: bounds.center.clLocation,
            span: MKCoordinateSpan(
                latitudeDelta: max(bounds.latitudeSpan * 1.5, 0.05),
                longitudeDelta: max(bounds.longitudeSpan * 1.5, 0.05)
            )
        )
        withAnimation(.easeInOut(duration: 1.5)) { position = .region(region) }
    }

    private static func stroke(width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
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
