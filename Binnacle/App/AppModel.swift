import SwiftUI
import UIKit

/// Creates every model and passes messages between them. Views read from here.
@MainActor @Observable final class AppModel {
    let settings: Settings
    let hub: DriveHub
    let nav: Navigator
    let road: RoadInfo
    let map = MapModel()
    let obd: OBDManager
    let vision = RoadVision()
    let dashcam: Dashcam
    let alerts: AlertCenter
    let hazards: RoadHazards
    let host = LinkHost()
    let sender = LinkSender()
    let demo = DemoDrive()
    let weather = WeatherStore()
    let music: MusicStore
    let trips = TripLog()
    let web = WebModel()

    var panel: Panel = .map { didSet { if panel.tab == .car { carPanel = panel } } }
    /// Where the Car tab was left.
    @ObservationIgnored private var carPanel = Panel.car
    var timer = RunTimer()
    /// The time to the minute, for the clock.
    private(set) var now = Date.now
    /// Whether it's dark outside, for the automatic appearance.
    private var isDark = false
    private(set) var phoneSightings: [Sighting] = []
    @ObservationIgnored private var phoneSightingsAt = Date.distantPast
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var inBackground = false
    @ObservationIgnored private var routeInfoFollows: UUID?
    @ObservationIgnored private var overLimitWatch = OverLimitWatch()
    @ObservationIgnored private var visionWatch = VisionWatch()

    init() {
        let settings = Settings()
        self.settings = settings
        hub = .init(settings: settings)
        let voice = VoiceGuide()
        nav = .init(settings: settings, voice: voice)
        alerts = .init(settings: settings, voice: voice)
        hazards = .init(settings: settings)
        dashcam = .init(settings: settings, vision: vision)
        road = .init(settings: settings)
        obd = .init(settings: settings)
        music = .init(settings: settings)
        connectModels()
        isDark = isDark(at: now)
    }

    private func connectModels() {
        hub.carSpeed = { [weak self] in self?.speedFromCar }
        hub.onFix = { [weak self] in self?.moved(to: $0) }
        hub.onDeviceFix = { [weak self] in self?.sender.send(.fix($0)) }
        host.onMessage = { [weak self] in self?.received($0) }
        vision.onSightings = { [weak self] in
            self?.sender.send(.sightings($0))
            self?.watch($0)
        }
        nav.laneAdvice = { [weak self] maneuver in
            self?.road.guide.lanes(for: maneuver).flatMap(RoadGuide.advice)
        }
    }

    private var speedFromCar: Double? {
        if demo.running { return demo.telemetry.speed }
        return obd.live && obd.telemetry.isFresh ? obd.telemetry.speed : nil
    }

    private func moved(to fix: Fix) {
        nav.update(fix)
        followRouteWithRoadInfo()
        road.update(fix, along: nav.active ? nav.along : nil)
        trips.update(fix)
        timer.update(speed: fix.speed, at: fix.time)
        weather.refresh(at: fix.coordinate)
        vision.noteSpeed(hub.speed)
        web.setLocked(locked)
        watchRoad(from: fix)
    }

    /// Starts over with road data whenever the active route changes, including after a reroute.
    private func followRouteWithRoadInfo() {
        guard !demo.running else { return }
        let route = nav.active ? nav.route : nil
        guard route?.id != routeInfoFollows else { return }
        routeInfoFollows = route?.id
        if let route { road.follow(route.line) } else { road.reset() }
    }

    private func received(_ message: LinkMessage) {
        switch message {
        case .fix(let fix):
            hub.receiveFromPhone(fix)
        case .destination(let place):
            if !demo.running { navigate(to: .init(place)) }
        case .sightings(let sightings):
            phoneSightings = sightings
            phoneSightingsAt = .now
            if !vision.active { watch(sightings) }
        case .hello:
            break
        }
    }
}

// MARK: - What the views show

extension AppModel {
    var units: UnitSystem { settings.prefs.units }
    var telemetry: Telemetry { demo.running ? demo.telemetry : obd.telemetry }
    var hasEngineData: Bool { demo.running || obd.live }
    var locked: Bool { settings.prefs.lockWhileDriving && hub.moving }
    var usesRoadData: Bool { demo.running || settings.prefs.roadData == true }

    var overLimit: Bool {
        guard let limit = road.limit else { return false }
        return hub.speed > limit + settings.prefs.overLimitBy / units.speed(1)
    }

    /// Lanes for the next turn, once it's close enough to matter.
    var lanes: [Lane]? {
        guard nav.active, let next = nav.next, nav.toNext < max(400, hub.speed * 30) else { return nil }
        return road.guide.lanes(for: next)
    }

    var sightings: [Sighting] {
        if demo.running { return demoTraffic }
        if vision.active { return vision.sightings }
        return phoneSightings
    }

    /// A car ahead, one drifting past on the right, and oncoming traffic now and then.
    private var demoTraffic: [Sighting] {
        func car(_ id: Int, ahead: Double, side: Double) -> Sighting {
            .init(id: id, kind: .car, ahead: ahead, side: side, box: .zero, confidence: 1)
        }
        let time = demo.clock
        var cars = [
            car(9001, ahead: 11 + hub.speed * 0.7 + sin(time / 7) * 3, side: 0),
            car(9002, ahead: 7 + sin(time / 11) * 9, side: 3.6),
        ]
        let travelled = time * (hub.speed + 9)
        let oncoming = travelled.truncatingRemainder(dividingBy: 190)
        if 20..<150 ~= oncoming {
            cars.append(car(9100 + Int(travelled / 190) % 50, ahead: 130 - oncoming, side: -3.6))
        }
        return cars
    }

    var night: Bool {
        switch settings.prefs.appearance {
        case .day: return false
        case .night: return true
        case .auto: return isDark
        }
    }

    private func isDark(at time: Date) -> Bool {
        if let sunrise = weather.forecast?.sunrise, let sunset = weather.forecast?.sunset,
            Calendar.current.isDate(sunrise, inSameDayAs: time)
        {
            return time < sunrise || time > sunset
        }
        return !(7..<19 ~= Calendar.current.component(.hour, from: time))
    }
}

// MARK: - Alerts

extension AppModel {
    /// The dashboard speaks for both devices, so a phone that only feeds it stays quiet.
    private var givesAlerts: Bool { !sender.linked }

    private func watchRoad(from fix: Fix) {
        guard givesAlerts else { return alerts.clear() }
        if overLimitWatch.update(isOver: overLimit, at: fix.time) {
            alerts.sound(.overLimit, saying: "You’re over the limit.")
        }
        let news = hazards.update(fix, on: nav.active ? nav.route?.line : nil, along: nav.along)
        if let new = news.new { alerts.sound(new.hazard.kind.alert, saying: Self.words(for: new, isRow: news.isRow)) }
        alerts.showAhead(news.current.map { card(for: $0, isRow: news.isRow) })
    }

    private func watch(_ sightings: [Sighting]) {
        guard givesAlerts, !demo.running, let kind = visionWatch.update(sightings, speed: hub.speed, at: .now),
            alerts.isOn(kind)
        else { return }
        switch kind {
        case .greenLight: tell(kind, title: "Green light", saying: "The light is green.")
        case .trafficMoving: tell(kind, title: "Traffic is moving", saying: "Traffic ahead is moving.")
        default: tell(.tooClose, title: "Keep your distance", saying: "Keep your distance.")
        }
    }

    private func tell(_ kind: AlertKind, title: String, saying text: String) {
        alerts.showMoment(.init(kind: kind, title: title, isUrgent: kind == .tooClose))
        alerts.sound(kind, saying: text)
    }

    private func card(for ahead: HazardAhead, isRow: Bool) -> AlertCenter.Card {
        let hazard = ahead.hazard
        return .init(
            kind: hazard.kind.alert,
            title: Self.title(for: hazard.kind, isRow: isRow),
            distance: (ahead.distance / 10).rounded() * 10,
            limit: hazard.limit,
            isUrgent: hazard.kind.alert == .camera && hub.speed > (hazard.limit ?? road.limit ?? .infinity) + 0.5
        )
    }

    private static func title(for kind: Hazard.Kind, isRow: Bool) -> String {
        switch kind {
        case .speedCamera: "Speed camera"
        case .averageSpeedCamera: "Average speed check"
        case .redLightCamera: "Red-light camera"
        case .crossing: "Rail crossing"
        case .bump: isRow ? "Speed bumps" : "Speed bump"
        }
    }

    private static func words(for ahead: HazardAhead, isRow: Bool) -> String {
        "\(title(for: ahead.hazard.kind, isRow: isRow)) ahead."
    }

    func setStyle(_ style: AlertStyle, of kind: AlertKind) {
        settings.prefs.setStyle(style, of: kind)
        // Cameras are only asked for while they're wanted.
        guard kind == .camera else { return }
        if demo.running { hazards.marksChanged() } else { hazards.reset() }
    }

    func setMapSigns(_ on: Bool) {
        settings.prefs.mapSigns = on
        hazards.marksChanged()
    }

    func setRoadHazards(_ on: Bool) {
        settings.prefs.roadHazards = on
        if !demo.running { hazards.reset() }
    }
}

// MARK: - Navigation and demo

extension AppModel {
    /// The Car tab comes back where it was left, and tapping it again goes to its start. More always shows its list.
    func open(_ tab: PanelTab) {
        panel = tab == .car && panel.tab != .car ? carPanel : tab.panels[0]
    }

    func navigate(to destination: Destination) {
        panel = .map
        nav.plan(to: destination, from: hub.fix?.coordinate)
    }

    func startRoute() {
        nav.start()
        map.recenter()
        if let fix = hub.fix { moved(to: fix) }
    }

    /// Ends the route, or the whole demo when that's what is driving it.
    func endRoute() {
        if demo.running { stopDemo() } else { nav.stop() }
        map.recenter()
    }

    func setRoadData(_ on: Bool) {
        settings.prefs.roadData = on
        road.reset()
        routeInfoFollows = nil
    }

    func startDemo() {
        settings.prefs.onboarded = true
        panel = .map
        map.recenter()
        demo.begin(hub: hub, nav: nav, road: road, hazards: hazards, settings: settings)
        music.setDemo(true)
    }

    func stopDemo() {
        demo.end(hub: hub, nav: nav, road: road)
        music.setDemo(false)
        hazards.reset()
        alerts.clear()
        timer.reset()
        hub.begin()
    }
}

// MARK: - App lifecycle and links

extension AppModel {
    func launch() {
        #if DEBUG
            applyLaunchArguments()
        #endif
        guard clock == nil else { return }
        if settings.prefs.onboarded { activate() }
        clock = Task {
            while !Task.isCancelled {
                everySecond()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Changes only what looks different, because every change here redraws the views that show it.
    private func everySecond() {
        let time = Date.now
        if !Calendar.current.isDate(time, equalTo: now, toGranularity: .minute) { now = time }
        isDark = isDark(at: time)
        hub.checkSignal()
        web.setLocked(locked)
        if !hub.hasSignal { vision.noteSpeed(nil) }
        if time.timeIntervalSince(phoneSightingsAt) > 2 { phoneSightings = [] }
        if !inBackground { music.tick() }
    }

    func activate() {
        hub.begin()
        obd.resume()
        music.start()
        if settings.prefs.hostEnabled { setHost(true) }
        if settings.prefs.senderEnabled { setSender(true) }
        setAwake(settings.prefs.keepAwake)
    }

    /// iOS closes sockets while the app is suspended, so reopen anything that didn’t survive.
    func foreground() {
        inBackground = false
        guard clock != nil, settings.prefs.onboarded else { return }
        if settings.prefs.hostEnabled, host.peer == nil { setHost(true) }
        if settings.prefs.senderEnabled, !sender.linked { setSender(true) }
        setAwake(settings.prefs.keepAwake)
    }

    /// A phone that's sending its GPS keeps running, but only for that.
    func background() {
        inBackground = true
        if sender.linked { return }
        trips.finish()
        if vision.active { vision.stop() }
    }

    func setAwake(_ on: Bool) { UIApplication.shared.isIdleTimerDisabled = on }

    /// Receive GPS from an iPhone.
    func setHost(_ on: Bool) {
        settings.prefs.hostEnabled = on
        if on { host.start(code: settings.prefs.linkCode, port: Self.debugPort ?? 0) } else { host.stop() }
    }

    /// Send this device's GPS to a dashboard.
    func setSender(_ on: Bool) {
        settings.prefs.senderEnabled = on
        hub.setBackground(on)
        guard on else { return sender.stop() }
        hub.begin()
        sender.start(
            code: settings.prefs.senderCode,
            direct: Self.debugPort.map { .hostPort(host: "127.0.0.1", port: .init(rawValue: $0)!) }
        )
    }
}
