import SwiftUI

/// Decides how each alert reaches the driver: a card on screen, and a voice, a tone or nothing to hear.
@MainActor @Observable final class AlertCenter {
    struct Card: Equatable {
        var kind: AlertKind
        var title: String
        /// Metres, already rounded so the card doesn't redraw for every metre.
        var distance: Double?
        /// Metres per second.
        var limit: Double?
        var isUrgent = false
    }

    /// What's coming up on the road, for as long as it is.
    private(set) var ahead: Card?
    /// Something that just happened. It leaves by itself.
    private(set) var moment: Card?

    var card: Card? { moment ?? ahead }

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let voice: VoiceGuide
    @ObservationIgnored private var momentEnds: Task<Void, Never>?

    init(settings: Settings, voice: VoiceGuide) {
        self.settings = settings
        self.voice = voice
    }

    func isOn(_ kind: AlertKind) -> Bool { settings.prefs.style(of: kind) != .off }

    func sound(_ kind: AlertKind, saying text: String) {
        if settings.prefs.muted { return }
        switch settings.prefs.style(of: kind) {
        case .voice: voice.sayAlert(text)
        case .tone: voice.play(kind.chime)
        case .off: break
        }
    }

    func showAhead(_ card: Card?) { if card != ahead { ahead = card } }

    func showMoment(_ card: Card, for duration: Duration = .seconds(5)) {
        moment = card
        momentEnds?.cancel()
        momentEnds = Task {
            try? await Task.sleep(for: duration)
            if !Task.isCancelled { moment = nil }
        }
    }

    func clear() {
        momentEnds?.cancel()
        moment = nil
        showAhead(nil)
    }
}

/// Notices going over the limit once, not again on every wobble around it.
struct OverLimitWatch {
    private var overSince: Date?
    private var underSince: Date?
    private var hasWarned = false

    /// True at the moment to warn.
    mutating func update(isOver: Bool, at time: Date) -> Bool {
        if isOver {
            underSince = nil
            let since = overSince ?? time
            overSince = since
            guard !hasWarned, time.timeIntervalSince(since) >= 1.5 else { return false }
            hasWarned = true
            return true
        }
        overSince = nil
        let since = underSince ?? time
        underSince = since
        if time.timeIntervalSince(since) >= 5 { hasWarned = false }
        return false
    }
}
