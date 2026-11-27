/// A point on Earth in decimal degrees (WGS 84).
public struct Coordinate: Hashable, Sendable, Codable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public var isValid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }

    /// For display, e.g. `39.74° N, 104.99° W`.
    public var formatted: String {
        "\(Self.format(latitude, positive: "N", negative: "S")), \(Self.format(longitude, positive: "E", negative: "W"))"
    }

    private static func format(_ value: Double, positive: String, negative: String) -> String {
        let rounded = (abs(value) * 100).rounded() / 100
        let whole = Int(rounded)
        let hundredths = Int(((rounded - Double(whole)) * 100).rounded())
        let digits = hundredths < 10 ? "0\(hundredths)" : "\(hundredths)"
        return "\(whole).\(digits)° \(value < 0 ? negative : positive)"
    }
}
