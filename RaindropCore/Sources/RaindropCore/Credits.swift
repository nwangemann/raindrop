import Foundation

/// A source the app owes its data to, as shown on the about screen.
public struct Credit: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    /// What the app takes from it, in a few words.
    public let use: String
    /// The licence it is used under, in plain words.
    public let licence: String
    public let url: URL

    public init(name: String, use: String, licence: String, url: URL) {
        self.name = name
        self.use = use
        self.licence = licence
        self.url = url
    }
}

/// What the about screen says. The licences are recorded in `docs/data-sources.md`.
public enum AboutText {
    public static let summary =
        "Tap any point on Earth and follow a raindrop from where it lands to where it ends: "
        + "the streams, rivers and lakes it passes through on the way to the sea."

    /// What a person should know before trusting a journey.
    public static let caveats = [
        "The first stretch, from the drop to the nearest mapped stream, is a straight line, not the real slope of the land.",
        "Rivers come from a global model of where water flows. Canals, pipes, dams and diversions are not in it.",
        "Many small streams and some lakes have no name in the data. They are described by the water they lead to.",
    ]

    public static let credits: [Credit] = [
        Credit(
            name: "GEOGLOWS",
            use: "The river network (version 2 hydrography), which is derived from TDX-Hydro by the US National Geospatial-Intelligence Agency.",
            licence: "CC BY 4.0; TDX-Hydro is CC BY-SA 4.0",
            url: URL(string: "https://geoglows.org")!
        ),
        Credit(
            name: "GeoNames",
            use: "Names of streams, lakes and reservoirs.",
            licence: "CC BY 4.0",
            url: URL(string: "https://www.geonames.org")!
        ),
        Credit(
            name: "Natural Earth",
            use: "Names of major rivers, lakes and seas, and the coastline.",
            licence: "Public domain",
            url: URL(string: "https://www.naturalearthdata.com")!
        ),
        Credit(
            name: "Apple Maps",
            use: "The globe, its imagery and place names, and the names of seas for drops that land in them.",
            licence: "Apple's terms; see Legal on the map",
            url: URL(string: "https://www.apple.com/maps/")!
        ),
    ]
}
