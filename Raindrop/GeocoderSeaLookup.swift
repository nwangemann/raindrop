import CoreLocation
import RaindropCore

/// Asks the system's place lookup whether a point is in the sea, and which one.
///
/// Needs the network and is rate-limited by the system, so it is only asked about points
/// that have no river data, and any failure is "unknown" rather than an error.
struct GeocoderSeaLookup: SeaLookup {
    /// How long to wait for an answer before giving up.
    var patience: Duration = .seconds(4)

    func sea(at point: Coordinate) async -> SeaAnswer {
        await withTaskGroup(of: SeaAnswer.self) { group in
            group.addTask { await Self.ask(point) }
            group.addTask { [patience] in
                try? await Task.sleep(for: patience)
                return .unknown
            }
            let first = await group.next() ?? .unknown
            group.cancelAll()
            return first
        }
    }

    private static func ask(_ point: Coordinate) async -> SeaAnswer {
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        guard let place = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return .unknown }
        if let ocean = place.ocean { return .sea(name: ocean) }
        if let water = place.inlandWater { return .lake(name: water) }
        // A place with a country is not the open sea.
        if place.isoCountryCode != nil { return .land }
        return .unknown
    }
}
