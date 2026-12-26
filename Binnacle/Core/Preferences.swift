import SwiftUI

enum UnitSystem: String, Codable, CaseIterable, Identifiable {
    case metric
    case imperial

    var id: Self { self }
}

enum Appearance: String, Codable, CaseIterable, Identifiable {
    case auto
    case day
    case night

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "Auto"
        case .day: "Day"
        case .night: "Night"
        }
    }
}

enum GPSChoice: String, Codable, CaseIterable, Identifiable {
    case auto
    case device
    case phone

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "Automatic"
        case .device: "This device"
        case .phone: "Linked iPhone"
        }
    }
}

enum BodyStyle: String, Codable, CaseIterable, Identifiable {
    case coupe
    case sedan
    case hatch
    case suv
    case pickup

    var id: Self { self }

    var title: String {
        switch self {
        case .coupe: "Coupe"
        case .sedan: "Sedan"
        case .hatch: "Hatch"
        case .suv: "SUV"
        case .pickup: "Pickup"
        }
    }
}

struct SavedPlace: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var subtitle: String
    var lat: Double
    var lon: Double
}

struct WebFavorite: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var url: String

    static let starters = [
        WebFavorite(title: "YouTube", url: "https://www.youtube.com"),
        WebFavorite(title: "YouTube Music", url: "https://music.youtube.com"),
        WebFavorite(title: "Wikipedia", url: "https://www.wikipedia.org"),
        WebFavorite(title: "PlugShare", url: "https://www.plugshare.com"),
        WebFavorite(title: "Google", url: "https://www.google.com"),
        WebFavorite(title: "Radio Garden", url: "https://radio.garden"),
        WebFavorite(title: "Hacker News", url: "https://news.ycombinator.com"),
    ]
}

/// Everything the user can set. Saved as one JSON value, so renaming a property forgets its old value.
struct Preferences: Codable, Equatable {
    // Display
    var units: UnitSystem = Locale.current.measurementSystem == .metric ? .metric : .imperial
    var appearance: Appearance = .auto
    var keepAwake = true
    var onboarded = false

    // Car
    var carName = "My car"
    var body: BodyStyle = .coupe
    /// Hex RGB.
    var paint = "F2F3F1"

    // Navigation
    var gps: GPSChoice = .auto
    var voice = true
    /// Silences directions and alerts alike.
    var muted = false
    var avoidTolls = false
    var avoidHighways = false
    /// Traffic colours on the map.
    var showsTraffic = true
    var home: SavedPlace?
    var work: SavedPlace?
    var recents: [SavedPlace] = []

    // Speed limits and lanes
    /// Nil until the driver has been asked, because it shares the route.
    var roadData: Bool?
    var roadServer = RoadDataClient.publicServer
    /// In the driver's own units.
    var overLimitBy = 5.0

    // Alerts
    /// Only the ones changed from their usual style, by `AlertKind`.
    var alertStyles: [String: AlertStyle] = [:]
    /// Nil until the driver has been asked, because it shares the area they're in.
    var roadHazards: Bool?
    /// Draws signs, lights and hazards on the map, while `roadHazards` is on.
    var mapSigns = true

    // Dashcam
    var dashcam = false
    /// Minutes of video to keep.
    var dashcamMinutes = 2
    var dashcamShowsSpeed = true

    var lockWhileDriving = true

    // iPhone and iPad link
    /// The code this device shows as a dashboard.
    var linkCode = Self.newCode()
    var hostEnabled = false
    /// The code of the dashboard this device sends to.
    var senderCode = ""
    var senderEnabled = false

    // Music and web
    var musicSource: MusicSource = .apple
    var spotifyClientID = ""
    var webFavorites: [WebFavorite] = WebFavorite.starters

    // Car adapter
    /// "ble", "wifi", or empty when none is remembered.
    var obdKind = ""
    var obdID = ""
    var obdHost = "192.168.0.10"
    var obdPort = 35000

    /// No 0/O/1/I so the code survives being read aloud across a car.
    static func newCode() -> String {
        let characters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<8).map { _ in characters.randomElement()! })
    }
}
