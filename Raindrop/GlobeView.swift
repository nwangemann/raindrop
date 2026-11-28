import MapKit
import RaindropCore
import SwiftUI

/// The globe. Tap anywhere to place the raindrop and follow it; Reset clears it.
struct GlobeView: View {
    private static let homeCentre = Coordinate(latitude: 20, longitude: -40)
    private static let home = MapCameraPosition.camera(
        MapCamera(centerCoordinate: homeCentre.clLocation, distance: 30_000_000)
    )

#if DEBUG
    private static let start = TapProbe.camera ?? home
    @State private var probeDot: Coordinate?
#else
    private static let start = home
#endif

    @State private var position = GlobeView.start
    @State private var taps = TapResolver(mark: GlobeView.homeCentre)
    private static let wholeGlobeKm = 20_000.0

    /// Roughly how many kilometres the map shows across its shorter side.
    @State private var visibleKm = GlobeView.wholeGlobeKm
    @State private var model = JourneyModel(source: DataConfig.makeSource())

    /// How far the camera is from the ground, in metres; the fall starts from here.
    @State private var cameraDistance = 30_000_000.0
    /// Where the camera is diving to. Changing `fallCount` starts the dive.
    @State private var fallTarget: Coordinate?
    @State private var fallCount = 0
    /// True from the tap until the camera has landed and the splash has played.
    @State private var falling = false
    @State private var splash: Coordinate?
    @State private var fallTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                // Invisible; the tap resolver reads where the map draws it.
                Annotation("", coordinate: taps.mark.clLocation, anchor: .center) {
                    TapMark { taps.markDrawn(at: $0) }
                }
#if DEBUG
                if let probeDot {
                    Annotation("", coordinate: probeDot.clLocation, anchor: .center) { TapProbeDot() }
                }
#endif
                if let splash {
                    Annotation("", coordinate: splash.clLocation, anchor: .center) { LandingRipple() }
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
                cameraDistance = context.camera.distance
            }
            .mapCameraKeyframeAnimator(trigger: fallCount) { camera in
                // The dive: glide over the drop while gathering speed, then straight down.
                let plan = Fall(fromDistance: camera.distance)
                let target = fallTarget?.clLocation ?? camera.centerCoordinate
                KeyframeTrack(\MapCamera.centerCoordinate) {
                    CubicKeyframe(target, duration: plan.approach)
                }
                KeyframeTrack(\MapCamera.distance) {
                    for piece in plan.keyframes {
                        LinearKeyframe(piece.distance, duration: piece.duration)
                    }
                }
                KeyframeTrack(\MapCamera.heading) {
                    CubicKeyframe(0, duration: plan.approach)
                }
                KeyframeTrack(\MapCamera.pitch) {
                    CubicKeyframe(0, duration: plan.approach)
                }
            }
            .onTapGesture(coordinateSpace: .global) { point in
                guard !falling else { return }
                // The map's own conversion is off on the globe; the resolver corrects it.
                taps.tapped(at: point) { aim in
                    proxy.convert(aim, from: .global).map(Coordinate.init)
                } finish: { coordinate in
                    dropped(at: coordinate)
                }
            }
#if DEBUG
            .overlay(alignment: .top) {
                if TapProbe.isOn { TapProbeReadout(last: taps.last) }
            }
#endif
        }
        .accessibilityIdentifier("globe")
        .safeAreaInset(edge: .bottom) {
            JourneyPanel(
                state: model.state,
                retry: { model.retry() },
                reset: {
                    endFall()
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
            // While the camera is still falling, the fall shows the path when it is over.
            if !falling, case .loaded(let traced) = model.state { showWhole(traced.line) }
        }
    }

    /// A tap has been resolved; nil means it was not on the Earth, which does nothing.
    private func dropped(at coordinate: Coordinate?) {
#if DEBUG
        if TapProbe.isOn {
            probeDot = coordinate
            return
        }
#endif
        guard let coordinate else { return }
        withAnimation { model.drop(at: coordinate) }
        // With Reduce Motion on there is no dive; the camera just moves to the path when it is ready.
        if !reduceMotion { fall(to: coordinate) }
    }

    /// Dive from where the camera is down to the drop, splash, then pull back to show the path.
    private func fall(to drop: Coordinate) {
        endFall()
        let plan = Fall(fromDistance: cameraDistance)
        falling = true
        fallTarget = drop
        fallCount += 1
        fallTask = Task {
            try? await Task.sleep(for: .seconds(plan.duration))
            guard !Task.isCancelled else { return }
            splash = drop
            try? await Task.sleep(for: .seconds(LandingRipple.duration))
            guard !Task.isCancelled else { return }
            splash = nil
            falling = false
            if case .loaded(let traced) = model.state { showWhole(traced.line) }
        }
    }

    private func endFall() {
        fallTask?.cancel()
        fallTask = nil
        falling = false
        splash = nil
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
