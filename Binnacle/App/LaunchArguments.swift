import Foundation

extension AppModel {
    /// Two simulators on one Mac can talk over loopback with `-linkPort 45999`.
    static var debugPort: UInt16? {
        #if DEBUG
            let port = UserDefaults.standard.integer(forKey: "linkPort")
            return port > 0 ? UInt16(clamping: port) : nil
        #else
            return nil
        #endif
    }

    #if DEBUG
        /// Sets the app up from the command line for screenshots and testing. The README lists the arguments.
        func applyLaunchArguments() {
            let arguments = UserDefaults.standard
            if arguments.bool(forKey: "skipIntro") { settings.prefs.onboarded = true }
            if let look = arguments.string(forKey: "look").flatMap(Appearance.init) { settings.prefs.appearance = look }
            if let body = arguments.string(forKey: "body").flatMap(BodyStyle.init) { settings.prefs.body = body }
            if let paint = arguments.string(forKey: "paint") { settings.prefs.paint = paint }
            if let units = arguments.string(forKey: "unitSystem").flatMap(UnitSystem.init) {
                settings.prefs.units = units
            }
            if let code = arguments.string(forKey: "hostCode") {
                settings.prefs.linkCode = code
                settings.prefs.hostEnabled = true
            }
            if let code = arguments.string(forKey: "sendCode") {
                settings.prefs.senderCode = code
                settings.prefs.senderEnabled = true
            }
            if let host = arguments.string(forKey: "obdHost") {
                settings.prefs.obdHost = host
                settings.prefs.obdKind = "wifi"
            }
            if arguments.object(forKey: "roadData") != nil {
                settings.prefs.roadData = arguments.bool(forKey: "roadData")
            }
            if arguments.object(forKey: "roadHazards") != nil {
                settings.prefs.roadHazards = arguments.bool(forKey: "roadHazards")
            }
            if arguments.bool(forKey: "flat") { map.flat = true }
            if arguments.bool(forKey: "demo") { startDemo() }
            if let place = arguments.string(forKey: "goTo") { Task { await debugDrive(to: place) } }
            if let panel = arguments.string(forKey: "panel").flatMap(Panel.init) { self.panel = panel }
        }

        /// Starts the slowest route to "latitude,longitude", which gives the traffic check something to find.
        private func debugDrive(to text: String) async {
            let numbers = text.split(separator: ",").compactMap { Double($0) }
            guard numbers.count == 2 else { return }
            while hub.fix == nil { try? await Task.sleep(for: .seconds(1)) }
            navigate(
                to: .init(name: "Test", subtitle: "", coordinate: .init(latitude: numbers[0], longitude: numbers[1]))
            )
            while nav.phase == .planning { try? await Task.sleep(for: .seconds(1)) }
            let slowest = nav.routes.indices.max { nav.routes[$0].duration < nav.routes[$1].duration }
            nav.select(slowest ?? 0)
            startRoute()
        }
    #endif
}
