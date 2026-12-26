import SwiftUI

enum Panel: String, CaseIterable, Identifiable {
    case map, car, music, web, gauges, timer, vision, trips, weather, settings, more
    var id: Self { self }

    var title: String {
        switch self {
        case .map: "Map"
        case .car: "Car"
        case .music: "Music"
        case .web: "Web"
        case .gauges: "Gauges"
        case .timer: "Timer"
        case .vision: "Vision"
        case .trips: "Trips"
        case .weather: "Weather"
        case .settings: "Settings"
        case .more: "More"
        }
    }

    var symbol: String {
        switch self {
        case .map: "location.north.fill"
        case .car: "car.side.fill"
        case .music: "music.note"
        case .web: "globe"
        case .gauges: "gauge.with.needle.fill"
        case .timer: "stopwatch.fill"
        case .vision: "eye.fill"
        case .trips: "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .weather: "cloud.sun.fill"
        case .settings: "gearshape.fill"
        case .more: "square.grid.2x2.fill"
        }
    }
}

/// The few places the bottom bar leads to. Every panel belongs to one.
enum PanelTab: CaseIterable, Identifiable {
    case map, music, car, more
    var id: Self { self }

    /// The first one is where the tab starts.
    var panels: [Panel] {
        switch self {
        case .map: [.map]
        case .music: [.music]
        case .car: [.car, .gauges, .timer, .trips]
        case .more: [.more, .web, .vision, .weather, .settings]
        }
    }

    var title: String { panels[0].title }
    var symbol: String { panels[0].symbol }
}

extension Panel {
    var tab: PanelTab {
        switch self {
        case .map: .map
        case .music: .music
        case .car, .gauges, .timer, .trips: .car
        case .web, .vision, .weather, .settings, .more: .more
        }
    }
}
