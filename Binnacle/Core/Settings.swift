import SwiftUI

@MainActor @Observable final class Settings {
    var prefs: Preferences {
        didSet { if prefs != oldValue { save() } }
    }
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "preferences"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        prefs = Self.load(defaults.data(forKey: Self.key))
        save()
    }

    private func save() { defaults.set(try? JSONEncoder().encode(prefs), forKey: Self.key) }

    /// Overlays stored values on current defaults, so adding a preference never wipes the old ones.
    static func load(_ data: Data?) -> Preferences {
        let fresh = Preferences()
        guard let data, let old = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let baseData = try? JSONEncoder().encode(fresh),
            var base = try? JSONSerialization.jsonObject(with: baseData) as? [String: Any]
        else { return fresh }
        base.merge(old) { $1 }
        guard let merged = try? JSONSerialization.data(withJSONObject: base) else { return fresh }
        return (try? JSONDecoder().decode(Preferences.self, from: merged)) ?? fresh
    }

    func remember(_ place: SavedPlace) {
        prefs.recents.removeAll { $0.name == place.name && $0.subtitle == place.subtitle }
        prefs.recents.insert(place, at: 0)
        prefs.recents = Array(prefs.recents.prefix(12))
    }
}
