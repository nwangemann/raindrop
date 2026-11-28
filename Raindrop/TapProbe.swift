import MapKit
import RaindropCore
import SwiftUI

/// The invisible mark the `TapResolver` moves around; it reports where the map draws it.
struct TapMark: View {
    /// Any value that changes makes SwiftUI look at the mark's position again.
    var tick = 0
    let drawn: (CGPoint) -> Void

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityHidden(true)
            .onGeometryChange(for: CGPoint.self) { geometry in
                let frame = geometry.frame(in: .global)
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { centre in
                drawn(centre)
            }
    }
}

#if DEBUG
/// Debug-only check of tap accuracy.
///
/// Launch with `-tapProbeDistance <metres>` (optionally `-tapProbeLatitude`, `-tapProbeLongitude`):
/// the camera starts at that distance over that place, a tap places a dot instead of starting a
/// journey, and a readout shows how far the dot is from the tap, in points.
enum TapProbe {
    static var isOn: Bool { distance != nil }

    static var distance: Double? {
        let metres = UserDefaults.standard.double(forKey: "tapProbeDistance")
        return metres > 0 ? metres : nil
    }

    static var camera: MapCameraPosition? {
        guard let distance else { return nil }
        let defaults = UserDefaults.standard
        let latitude = defaults.object(forKey: "tapProbeLatitude") == nil ? 39 : defaults.double(forKey: "tapProbeLatitude")
        let longitude = defaults.object(forKey: "tapProbeLongitude") == nil ? -95 : defaults.double(forKey: "tapProbeLongitude")
        return .camera(MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            distance: distance
        ))
    }
}

/// Debug-only: start the camera somewhere other than the whole globe, so a UI test can tap a known place.
///
/// Launch with `-startDistance <metres>` and optionally `-startLatitude`, `-startLongitude`
/// (Denver when left out). A tap at the middle of the map then lands on that place.
enum StartCamera {
    static var camera: MapCameraPosition? {
        let defaults = UserDefaults.standard
        let distance = defaults.double(forKey: "startDistance")
        guard distance > 0 else { return nil }
        let latitude = defaults.object(forKey: "startLatitude") == nil ? 39.7392 : defaults.double(forKey: "startLatitude")
        let longitude = defaults.object(forKey: "startLongitude") == nil ? -104.9903 : defaults.double(forKey: "startLongitude")
        return .camera(MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            distance: distance
        ))
    }
}

struct TapProbeDot: View {
    var body: some View {
        Circle()
            .fill(.yellow)
            .stroke(.black, lineWidth: 1)
            .frame(width: 8, height: 8)
    }
}

struct TapProbeReadout: View {
    let last: TapResolver.Resolution?

    var body: some View {
        Text(text)
            .font(.caption.monospaced())
            .padding(8)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(.white)
            .accessibilityIdentifier("tap-probe-readout")
    }

    private var text: String {
        guard let last else { return "tap probe: tap the map" }
        let tap = String(format: "tap %.0f,%.0f", last.tap.x, last.tap.y)
        guard let coordinate = last.coordinate else { return "\(tap)\nnot on the Earth (\(last.steps) steps)" }
        let ms = Int(last.took / .milliseconds(1))
        return String(format: "%@ → %.3f,%.3f\noff by %.1f after %d steps, %d ms",
                      tap, coordinate.latitude, coordinate.longitude, last.offset ?? .nan, last.steps, ms)
    }
}
#endif
