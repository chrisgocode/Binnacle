import MediaPlayer
import MusicKit
import SwiftUI

/// A playlist or album, with its words read once. Reading them from the library is slow when it's a big one.
struct AppleCollection: Identifiable, @unchecked Sendable {
    let id: UInt64
    let title: String
    let subtitle: String
    /// Never changes once read, so any thread may use it.
    let media: MPMediaItemCollection

    nonisolated static func playlists() -> [Self] {
        (MPMediaQuery.playlists().collections as? [MPMediaPlaylist] ?? []).lazy
            .map { (playlist: $0, songs: $0.count) }
            .filter { $0.songs > 0 }
            .prefix(120)
            .map {
                .init(
                    id: $0.playlist.persistentID,
                    title: $0.playlist.name ?? "Playlist",
                    subtitle: "\($0.songs) songs",
                    media: $0.playlist
                )
            }
    }

    nonisolated static func albums() -> [Self] {
        (MPMediaQuery.albums().collections ?? []).prefix(120).map { album in
            let song = album.representativeItem
            return .init(
                id: album.persistentID,
                title: song?.albumTitle ?? "Album",
                subtitle: song?.albumArtist ?? "",
                media: album
            )
        }
    }

    /// Decoded away from the main thread, and only for covers on screen.
    func cover() async -> UIImage? {
        await Task.detached { media.representativeItem?.artwork?.image(at: .init(width: 300, height: 300)) }.value
    }
}

/// Controls the Music app's own player and browses the library on this device.
@MainActor @Observable final class AppleMusicClient {
    private(set) var authorization = MPMediaLibrary.authorizationStatus()
    private(set) var track: Track?
    private(set) var playing = false
    private(set) var position = 0.0

    private(set) var playlists: [AppleCollection] = []
    private(set) var albums: [AppleCollection] = []
    private(set) var libraryLoaded = false
    private(set) var results: [Song] = []

    /// Something to tell the user.
    private(set) var message: String?

    @ObservationIgnored private var started = false
    private var player: MPMusicPlayerController { .systemMusicPlayer }

    func start() {
        guard authorization == .authorized, !started else { return }
        started = true
        player.beginGeneratingPlaybackNotifications()
        for name in [
            Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange,
            .MPMusicPlayerControllerPlaybackStateDidChange,
        ] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.readPlayer() }
            }
        }
        Task {
            playlists = await Task.detached { AppleCollection.playlists() }.value
            albums = await Task.detached { AppleCollection.albums() }.value
            libraryLoaded = true
        }
        readPlayer()
    }

    /// iOS only asks once. After a refusal, Settings is the only way back.
    func authorize() {
        if authorization == .denied || authorization == .restricted {
            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            return
        }
        Task {
            authorization = await MPMediaLibrary.requestAuthorization()
            start()
        }
    }

    private func readPlayer() {
        playing = player.playbackState == .playing
        track = player.nowPlayingItem.map { item in
            Track(
                title: item.title ?? "Unknown",
                artist: item.artist ?? "",
                length: item.playbackDuration,
                art: item.artwork?.image(at: .init(width: 600, height: 600))
            )
        }
        tick()
    }

    func tick() {
        guard started else { return }
        let time = player.currentPlaybackTime
        position = time.isFinite ? max(0, time) : 0
    }

    // MARK: Control

    func toggle() { if playing { player.pause() } else { player.play() } }
    func next() { player.skipToNextItem() }
    func previous() { if position > 4 { player.skipToBeginning() } else { player.skipToPreviousItem() } }

    func seek(_ seconds: Double) {
        position = seconds
        player.currentPlaybackTime = seconds
    }

    func play(_ collection: AppleCollection) {
        player.setQueue(with: collection.media)
        player.play()
    }

    func play(_ song: Song) {
        Task {
            do {
                SystemMusicPlayer.shared.queue = [song]
                try await SystemMusicPlayer.shared.play()
            } catch {
                message = "This song needs an Apple Music subscription."
            }
        }
    }

    // MARK: Search

    /// Searches the whole Apple Music catalogue. That needs the MusicKit service enabled for this
    /// bundle ID, so say so plainly when it isn't.
    func search(_ text: String) async {
        guard !text.isEmpty else {
            results = []
            return
        }
        do {
            var request = MusicCatalogSearchRequest(term: text, types: [Song.self])
            request.limit = 25
            results = Array(try await request.response().songs)
            message = nil
        } catch {
            if Task.isCancelled { return }
            results = []
            message = "Apple Music search isn’t available. Your library still works below."
        }
    }
}
