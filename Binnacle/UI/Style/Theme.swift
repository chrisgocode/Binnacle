import SwiftUI

/// Graphite and stone, with one hot colour: the vermilion of an instrument needle.
enum Theme {
    /// The page behind everything.
    static let ground = adaptive(day: groundDay, night: groundNight)
    static let panel = adaptive(day: 0xF6F7F7, night: 0x15181A)
    /// Controls that sit on a panel.
    static let raised = adaptive(day: 0xE9EBEC, night: 0x22272A)
    static let line = adaptive(day: 0xD3D7D9, night: 0x2B3134)

    static let ink = adaptive(day: 0x15181A, night: 0xF0F2F2)
    /// Secondary text.
    static let dim = adaptive(day: 0x5C6468, night: 0x98A1A5)

    static let accent = Color(uiColor: routeColor)
    static let good = adaptive(day: 0x18794E, night: 0x46C08A)
    static let alarm = adaptive(day: 0xC8102E, night: 0xFF5263)

    /// Behind white text, the same day and night.
    static let alarmFill = Color(uiColor: UIColor(rgb: 0xC8102E))
    /// The dark direction sign, the same day and night.
    static let sign = Color(uiColor: UIColor(rgb: 0x1B1F22))
    /// The accent, for MapKit overlays.
    static let routeColor = UIColor(rgb: 0xF24B15)

    private static let groundDay: UInt32 = 0xE4E6E7
    private static let groundNight: UInt32 = 0x0A0C0D

    /// `ground` for SceneKit, which doesn't follow the appearance by itself.
    static func groundColor(night: Bool) -> UIColor { UIColor(rgb: night ? groundNight : groundDay) }

    private static func adaptive(day: UInt32, night: UInt32) -> Color {
        Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? night : day) })
    }
}

extension Font {
    /// Wide figures, like the numerals on an instrument face.
    static func dial(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).width(.expanded).monospacedDigit()
    }
}
