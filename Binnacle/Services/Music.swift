import SwiftUI
import UIKit

enum MusicSource: String, Codable, CaseIterable, Identifiable {
    case apple
    case spotify

    var id: Self { self }
    var title: String { self == .apple ? "Apple Music" : "Spotify" }
}

struct Track: Equatable {
    var title: String
    var artist: String
    /// Seconds.
    var length: Double
    var art: UIImage?
    var artURL: URL?
}

/// What the player controls need from whichever service is behind them.
@MainActor protocol MusicPlayer: AnyObject {
    var track: Track? { get }
    var playing: Bool { get }
    var position: Double { get }
    func toggle()
    func next()
    func previous()
    func seek(_ seconds: Double)
}

extension AppleMusicClient: MusicPlayer {}
extension SpotifyClient: MusicPlayer {}

/// One face for the cluster and Music screen, whichever service is chosen.
@MainActor @Observable final class MusicStore {
    let apple = AppleMusicClient()
    let spotify: SpotifyClient
    private(set) var demo = false

    @ObservationIgnored private let settings: Settings
    private var demoPlayer = DemoPlayer()
    @ObservationIgnored private var ticks = 0

    init(settings: Settings) {
        self.settings = settings
        spotify = .init(settings: settings)
    }

    var source: MusicSource { settings.prefs.musicSource }

    private var player: MusicPlayer {
        if demo { return demoPlayer }
        return source == .apple ? apple : spotify
    }

    var connected: Bool {
        if demo { return true }
        return source == .apple ? apple.authorization == .authorized : spotify.signedIn
    }

    var track: Track? { player.track }
    var playing: Bool { player.playing }
    var position: Double { player.position }

    func toggle() { player.toggle() }
    func next() { player.next() }
    func previous() { player.previous() }
    func seek(_ seconds: Double) { player.seek(seconds) }

    func start() {
        switch source {
        case .apple: apple.start()
        case .spotify: Task { await spotify.load() }
        }
    }

    func setDemo(_ isOn: Bool) {
        demo = isOn
        demoPlayer = .init()
    }

    /// Called once a second.
    func tick() {
        ticks += 1
        if demo {
            demoPlayer.advance(1)
            return
        }
        switch source {
        case .apple:
            apple.tick()
        case .spotify:
            spotify.advance(1)
            if ticks.isMultiple(of: spotify.playing ? 4 : 8) { Task { await spotify.poll() } }
        }
    }
}

/// Pretend music for the demo drive.
@MainActor @Observable final class DemoPlayer: MusicPlayer {
    private static let tracks = [
        Track(title: "Coast Road, 5 a.m.", artist: "The Understudies", length: 214),
        Track(title: "Paper Harbour", artist: "Lena Quist", length: 187),
        Track(title: "Second Gear", artist: "Motor Pool", length: 241),
    ]

    private var index = 0
    private(set) var playing = true
    private(set) var position = 41.0

    var track: Track? { Self.tracks[index] }

    func toggle() { playing.toggle() }
    func next() { skip(by: 1) }
    func previous() { skip(by: -1) }
    func seek(_ seconds: Double) { position = seconds }

    func advance(_ seconds: Double) {
        guard playing else { return }
        position += seconds
        if position >= Self.tracks[index].length { next() }
    }

    private func skip(by step: Int) {
        index = (index + step + Self.tracks.count) % Self.tracks.count
        position = 0
    }
}
