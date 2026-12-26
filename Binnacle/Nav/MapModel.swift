import SwiftUI

/// How the user has set up the map.
@MainActor @Observable final class MapModel {
    enum Look: String, CaseIterable {
        case standard
        case muted
        case satellite

        var title: String {
            switch self {
            case .standard: "Standard"
            case .muted: "Quiet"
            case .satellite: "Satellite"
            }
        }
    }

    var look: Look = .muted
    /// Seen from straight above, without tilt.
    var flat = false
    private(set) var following = true
    /// When the user last moved the map by hand, or the far future while it must stay put.
    @ObservationIgnored private(set) var freeSince = Date.distantPast

    func recenter() { following = true }

    /// Lets the user look around. The map returns to the car by itself after a while.
    func release() {
        following = false
        freeSince = .now
    }

    /// Stops following until something calls `recenter()`.
    func hold() {
        following = false
        freeSince = .distantFuture
    }
}
