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
    private static let start = TapProbe.camera ?? StartCamera.camera ?? home
    @State private var probeDot: Coordinate?
#else
    private static let start = home
#endif

    @State private var position = GlobeView.start
    /// The mark starts in the middle of the first view, where the map is sure to draw it:
    /// its first drawing is what tells the splash the map is ready.
    @State private var taps = TapResolver(mark: GlobeView.start.camera.map { Coordinate($0.centerCoordinate) } ?? GlobeView.homeCentre)
    private static let wholeGlobeKm = 20_000.0

    /// Roughly how many kilometres the map shows across its shorter side.
    @State private var visibleKm = GlobeView.wholeGlobeKm
    @State private var model = JourneyModel(source: DataConfig.makeSource(), seas: GeocoderSeaLookup())

    /// How far the camera is from the ground, in metres; the fall starts from here.
    @State private var cameraDistance = 30_000_000.0
    /// Where the camera is diving to. Changing `fallCount` starts the dive.
    @State private var fallTarget: Coordinate?
    @State private var fallCount = 0
    /// True from the tap until the camera has landed and the splash has played.
    @State private var falling = false
    @State private var splash: Coordinate?
    @State private var fallTask: Task<Void, Never>?
    /// When the dive in progress is due to land; nil when there is none.
    @State private var fallLands: ContinuousClock.Instant?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Called when the map has drawn its first annotation; the splash waits for this.
    var onMapReady: () -> Void = {}
    /// Set for a few seconds after a tap that was not on the Earth; the hint says so.
    @State private var missedTap: Task<Void, Never>?
    @State private var showMissedTap = false
    /// The middle of the view; where a drop made without touching the map lands.
    @State private var cameraCentre = GlobeView.start.camera.map { Coordinate($0.centerCoordinate) } ?? GlobeView.homeCentre
    @State private var showingAbout = false
    @State private var mapReady = false
    /// Changes a few times a second until the map is ready. The mark's position only reaches
    /// SwiftUI on a view update, and nothing else updates this view while the splash is up.
    @State private var readyTick = 0

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                if case .loaded(let traced) = model.state, Self.drawsLines {
                    // A pale casing under the line keeps it readable over dark and light imagery alike.
                    let line = traced.line.points(forVisibleKm: visibleKm).map(\.clLocation)
                    MapPolyline(coordinates: line)
                        .stroke(.white.opacity(0.85), style: Self.stroke(width: 6))
                    // The water still ahead is pale; what the drop has travelled is solid.
                    MapPolyline(coordinates: line)
                        .stroke(Color.accentColor.opacity(0.4), style: Self.stroke(width: 3.5))
                    if let hop = traced.overland {
                        MapPolyline(coordinates: hop.map(\.clLocation))
                            .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [2, 6]))
                    }
                    if let travelled = model.focus?.travelled {
                        MapPolyline(coordinates: stretch(travelled, of: traced.line))
                            .stroke(Color.accentColor, style: Self.stroke(width: 3.5))
                    }
                    // The stage the drop is in stands out from the rest.
                    if let current = model.focus?.current {
                        let stage = stretch(current, of: traced.line)
                        MapPolyline(coordinates: stage)
                            .stroke(.white, style: Self.stroke(width: 8))
                        MapPolyline(coordinates: stage)
                            .stroke(Color.accentColor, style: Self.stroke(width: 5))
                    }
                    if let end = traced.line.points.last {
                        Marker(traced.journey.terminus.label, systemImage: "water.waves", coordinate: end.clLocation)
                            .tint(Theme.sea)
                    }
                }
                // Invisible; the tap resolver reads where the map draws it.
                Annotation("", coordinate: taps.mark.clLocation, anchor: .center) {
                    TapMark(tick: readyTick) { point in
                        taps.markDrawn(at: point)
                        // Before the map places the mark it sits at the corner; a real position means the map has drawn.
                        if !mapReady, point.x > 1, point.y > 1 {
                            mapReady = true
#if DEBUG
                            NSLog("RDPERF map ready")
                            if PerfSwitches.tours > 0 { tour() }
#endif
                            onMapReady()
                        }
                    }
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
            .mapStyle(.hybrid(elevation: Self.flatMap ? .flat : .realistic))
            .onMapCameraChange(frequency: .onEnd) { context in
                // What is in view decides how detailed a copy of the line is drawn.
                let span = context.region.span
                let km = min(span.latitudeDelta, span.longitudeDelta) * 111
                visibleKm = km.isFinite && km > 0 ? km : GlobeView.wholeGlobeKm
                cameraDistance = context.camera.distance
                fallInterrupted()
                cameraCentre = Coordinate(context.camera.centerCoordinate)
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
        .task {
            while !mapReady, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                readyTick += 1
            }
        }
        .overlay(alignment: .topTrailing) {
            Button("About Raindrop", systemImage: "info") { showingAbout = true }
                .buttonStyle(GlassIconButtonStyle())
                .glass(in: Circle())
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .mapChrome()
                .padding(.trailing, 12)
                .padding(.top, 4)
                .accessibilityIdentifier("about-open")
        }
        .sheet(isPresented: $showingAbout) { AboutView() }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                // Restart and Reset can be taken back for a few seconds; a tap on the map is still a new drop.
                if let offer = model.undoOffer {
                    UndoBar(offer: offer) {
                        withAnimation { model.undo() }
                    } expire: {
                        model.dismissUndo(offer.id)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                JourneyPanel(
                    state: model.state,
                    missedTap: showMissedTap,
                    // For anyone who cannot aim a tap at the map, VoiceOver users first of all.
                    dropAtCentre: { dropped(at: cameraCentre) },
                    cursor: model.cursor,
                    nextStage: { model.nextStage() },
                    previousStage: { model.previousStage() },
                    showStage: { model.showStage($0) },
                    restart: { model.restartJourney() },
                    retry: { model.retry() },
                    reset: {
                        endFall()
                        withAnimation(reduceMotion ? nil : .default) {
                            model.reset()
                            position = GlobeView.home
                        }
                    }
                )
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
            // Text grows with the system setting up to here; beyond it the card would hide the map.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .mapChrome()
            .animation(.default, value: panelKey)
            .animation(.default, value: model.undoOffer)
        }
#if DEBUG
        .onChange(of: model.lastLoadSeconds) {
            // For measuring against the performance budgets; read with `log stream`.
            NSLog("RDPERF load %.3f s", model.lastLoadSeconds ?? -1)
        }
#endif
        .onChange(of: model.cursor?.index) {
            // A journey has loaded or the stage has changed. While the camera is still falling,
            // the fall goes to the stage when it is over.
            if !falling { showStage() }
        }
    }

#if DEBUG
    private static var drawsLines: Bool { !PerfSwitches.noLines }
    private static var flatMap: Bool { PerfSwitches.flat }

    /// Drop at the middle of the view and step through every stage; for repeatable measurements.
    private func tour() {
        Task {
            let place = cameraCentre
            for run in 1...PerfSwitches.tours {
                try? await Task.sleep(for: .seconds(1.5))
                dropped(at: place)
                // The fall, the splash and the flight to the first stage.
                try? await Task.sleep(for: .seconds(8))
                while model.cursor?.canGoForward == true {
                    model.nextStage()
                    try? await Task.sleep(for: .seconds(3))
                }
                try? await Task.sleep(for: .seconds(3))
                NSLog("RDPERF tour %d done", run)
                if run < PerfSwitches.tours {
                    endFall()
                    model.reset()
                    position = GlobeView.home
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
    }
#else
    private static let drawsLines = true
    private static let flatMap = false
#endif

    /// A tap has been resolved; nil means it was not on the Earth, which does nothing.
    private func dropped(at coordinate: Coordinate?) {
#if DEBUG
        if TapProbe.isOn {
            probeDot = coordinate
            return
        }
#endif
        missedTap?.cancel()
        guard let coordinate else {
            // Sky, the very edge of the globe, or the far side of a pole: say so for a moment.
            withAnimation { showMissedTap = true }
            missedTap = Task {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                withAnimation { showMissedTap = false }
            }
            return
        }
        showMissedTap = false
        withAnimation { model.drop(at: coordinate) }
        // With Reduce Motion on there is no dive; the camera just moves to the path when it is ready.
        if !reduceMotion { fall(to: coordinate) }
    }

    /// Dive from where the camera is down to the drop, splash, then go to the stage the journey is at.
    private func fall(to drop: Coordinate) {
        endFall()
        let plan = Fall(fromDistance: cameraDistance)
        falling = true
        fallTarget = drop
        fallLands = .now + .seconds(plan.duration)
        fallCount += 1
        fallTask = Task {
            try? await Task.sleep(for: .seconds(plan.duration))
            guard !Task.isCancelled else { return }
            fallLands = nil
            splash = drop
            try? await Task.sleep(for: .seconds(LandingRipple.duration))
            guard !Task.isCancelled else { return }
            splash = nil
            falling = false
            showStage()
        }
    }

    private func endFall() {
        fallTask?.cancel()
        fallTask = nil
        fallLands = nil
        falling = false
        splash = nil
    }

    /// The camera has come to rest. If that is well before the dive was due to land, a touch has
    /// stopped it: drop the rest of the fall and its splash, and go to the stage at once, so the
    /// app does not sit still and then splash somewhere the drop is not.
    private func fallInterrupted() {
        guard falling, let fallLands, ContinuousClock.now < fallLands - .milliseconds(400) else { return }
        endFall()
        showStage()
    }

    /// Fly the camera to the stage the journey is at, with some room around it.
    private func showStage() {
        guard let box = model.focus?.region else { return }
        let region = MKCoordinateRegion(
            center: box.center.clLocation,
            span: MKCoordinateSpan(latitudeDelta: box.latitudeSpan, longitudeDelta: box.longitudeSpan)
        )
        // With Reduce Motion on the camera cuts to the stage instead of flying.
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.2)) { position = .region(region) }
    }

    /// A stretch of the line, as detailed as what is in view needs.
    private func stretch(_ range: ClosedRange<Int>, of line: JourneyLine) -> [CLLocationCoordinate2D] {
        line.points(in: range, forVisibleKm: visibleKm).map(\.clLocation)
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
