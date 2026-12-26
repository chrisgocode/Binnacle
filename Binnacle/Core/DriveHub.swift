import CoreLocation
import SwiftUI

/// Owns the current fix no matter where it came from, and derives everything the cluster shows.
@MainActor @Observable final class DriveHub: NSObject {
    private(set) var fix: Fix?
    /// Where the current fix came from, or nil before the first one. Changes far less often than `fix`.
    private(set) var source: LocationSource?
    private(set) var hasSignal = false
    /// The speed shown to the driver, in m/s.
    private(set) var speed = 0.0
    private(set) var speedFromCar = false
    private(set) var heading = 0.0
    /// Speeding up or slowing down, in m/s².
    private(set) var accel = 0.0
    /// Sideways force in a bend, in m/s². Right is positive.
    private(set) var lateral = 0.0
    private(set) var moving = false
    private(set) var auth: CLAuthorizationStatus = .notDetermined

    // Current trip
    private(set) var tripDistance = 0.0
    private(set) var tripMoving = 0.0
    private(set) var topSpeed = 0.0

    @ObservationIgnored var demo = false
    /// The car's own speed, when an adapter reports it.
    @ObservationIgnored var carSpeed: (() -> Double?)?
    @ObservationIgnored var onFix: ((Fix) -> Void)?
    /// Every fix from this device's GPS, including those not used for the dashboard.
    @ObservationIgnored var onDeviceFix: ((Fix) -> Void)?

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var lastSpeed: (value: Double, time: Date)?
    @ObservationIgnored private var lastCourse: (value: Double, time: Date)?
    @ObservationIgnored private var lastPhoneFix = Date.distantPast

    /// Closer samples make rates of change too noisy.
    private static let shortestGap = 0.2
    /// Below this, a GPS course is meaningless.
    private static let crawling = 0.8

    init(settings: Settings) {
        self.settings = settings
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        auth = manager.authorizationStatus
    }

    var phoneFresh: Bool { Date.now.timeIntervalSince(lastPhoneFix) < 5 }
    var average: Double { tripMoving > 5 ? tripDistance / tripMoving : 0 }

    func begin() {
        switch auth {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        default: break
        }
    }

    /// The iPhone must keep sending with its screen off while it's the iPad's GPS.
    func setBackground(_ isOn: Bool) {
        manager.allowsBackgroundLocationUpdates = isOn
        manager.showsBackgroundLocationIndicator = isOn
    }

    /// Call regularly: a lost signal is noticed by nothing arriving.
    func checkSignal() { hasSignal = fix.map { Date.now.timeIntervalSince($0.time) < 8 } ?? false }

    func resetTrip() {
        tripDistance = 0
        tripMoving = 0
        topSpeed = 0
    }

    /// Starts from nothing, as when a demo drive begins or ends.
    func resetMotion() {
        fix = nil
        source = nil
        hasSignal = false
        speed = 0
        accel = 0
        lateral = 0
        moving = false
        lastSpeed = nil
        lastCourse = nil
        resetTrip()
        if !demo, let location = manager.location { receiveFromDevice(location) }
    }
}

// MARK: - Choosing a source

extension DriveHub {
    private func receiveFromDevice(_ location: CLLocation) {
        guard location.horizontalAccuracy >= 0 else { return }
        // iOS starts with the last place it knew, whose speed is long out of date.
        let isRecent = Date.now.timeIntervalSince(location.timestamp) < 8
        let fix = Fix(
            lat: location.coordinate.latitude,
            lon: location.coordinate.longitude,
            speed: isRecent ? max(0, location.speed) : 0,
            course: location.course,
            accuracy: location.horizontalAccuracy,
            altitude: location.altitude,
            time: location.timestamp,
            source: .device
        )
        onDeviceFix?(fix)
        if demo || settings.prefs.gps == .phone { return }
        // A Wi-Fi iPad reports a coarse position with no speed; the phone's GPS always beats that.
        if settings.prefs.gps == .auto && phoneFresh { return }
        accept(fix)
    }

    func receiveFromPhone(_ sent: Fix) {
        lastPhoneFix = .now
        if demo || settings.prefs.gps == .device { return }
        var fix = sent
        fix.source = .phone
        // Clocks differ between devices; arrival time is what matters here.
        fix.time = .now
        accept(fix)
    }

    /// Makes a fix the current one.
    func accept(_ received: Fix) {
        var fix = received
        let reported = carSpeed?()
        speedFromCar = reported != nil
        fix.speed = reported ?? fix.speed
        if fix.course < 0 { fix.course = heading }
        if fix.speed > Self.crawling || self.fix == nil { heading = fix.course }

        updateForces(with: fix)
        updateTrip(with: fix)

        speed = fix.speed < 0.5 ? 0 : fix.speed
        // Two thresholds, so it doesn't flicker while creeping in traffic.
        moving = fix.speed > (moving ? 1 : 2.2)
        self.fix = fix
        source = fix.source
        checkSignal()
        onFix?(fix)
    }

    private func updateForces(with fix: Fix) {
        if let last = lastSpeed {
            let gap = fix.time.timeIntervalSince(last.time)
            if gap >= Self.shortestGap {
                accel += ((fix.speed - last.value) / gap - accel) * min(1, gap * 2.5)
                lastSpeed = (fix.speed, fix.time)
            }
        } else {
            lastSpeed = (fix.speed, fix.time)
        }

        if let last = lastCourse {
            let gap = fix.time.timeIntervalSince(last.time)
            if gap >= Self.shortestGap {
                let turnRate = fix.speed > 2 ? Geo.wrap(fix.course - last.value) / gap * .pi / 180 : 0
                let force = max(-12, min(12, turnRate * fix.speed))
                lateral += (force - lateral) * min(1, gap * 2.5)
                lastCourse = (fix.course, fix.time)
            }
        } else {
            lastCourse = (fix.course, fix.time)
        }
    }

    private func updateTrip(with fix: Fix) {
        if let previous = self.fix, previous.source == fix.source {
            let gap = fix.time.timeIntervalSince(previous.time)
            if gap > 0, gap < 5, fix.speed > Self.crawling {
                tripDistance += fix.speed * gap
                tripMoving += gap
            }
        }
        // Device GPS can briefly report absurd speeds after a tunnel.
        if fix.speed < 60 || fix.source != .device { topSpeed = max(topSpeed, fix.speed) }
    }
}

extension DriveHub: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            auth = self.manager.authorizationStatus
            if auth != .notDetermined { begin() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        MainActor.assumeIsolated { receiveFromDevice(latest) }
    }

    /// Nothing to do: Core Location keeps trying, and the status row already shows a lost signal.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
