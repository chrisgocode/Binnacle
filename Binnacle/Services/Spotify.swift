import SwiftUI

/// Remote control for Spotify through its Web API. It drives whichever device Spotify is playing on:
/// this one, the phone, or the car.
@MainActor @Observable final class SpotifyClient {
    struct Device: Decodable, Identifiable, Equatable {
        let id: String?
        let name: String
        let type: String
        let isActive: Bool
    }

    /// A song or playlist that can be played.
    struct Item: Identifiable, Equatable {
        var id: String { uri }
        let uri: String
        let title: String
        let subtitle: String
        let art: URL?
        let isTrack: Bool
    }

    private enum Problem: Error {
        case noDevice
        case needsPremium
        case rateLimited
        case other(String)
    }

    private(set) var signedIn = false

    private(set) var track: Track?
    private(set) var saved = false
    private(set) var playing = false
    private(set) var position = 0.0
    private(set) var shuffle = false
    private(set) var device: Device?

    private(set) var devices: [Device] = []
    private(set) var playlists: [Item] = []
    private(set) var liked: [Item] = []
    private(set) var results: [Item] = []

    /// Something to tell the user.
    private(set) var message: String?

    @ObservationIgnored private let account: SpotifyAccount
    @ObservationIgnored private var trackURI: String?
    @ObservationIgnored private var polling = false
    /// Spotify asked for no requests before this time.
    @ObservationIgnored private var quietUntil = Date.distantPast

    init(settings: Settings) {
        account = SpotifyAccount {
            settings.prefs.spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        signedIn = account.signedIn
    }
}

// MARK: - Account

extension SpotifyClient {
    func signIn() {
        message = nil
        Task {
            do {
                guard try await account.signIn() else { return }
                signedIn = true
                await load()
            } catch SpotifyAccount.Problem.badClientID {
                message = "Paste the 32-character Client ID from your Spotify dashboard."
            } catch SpotifyAccount.Problem.cancelled {
                message = "Spotify sign-in was cancelled."
            } catch {
                message = "Spotify sign-in didn’t finish. Check the Client ID and redirect address."
            }
        }
    }

    func signOut() {
        account.signOut()
        signedIn = false
        clearPlayback()
        trackURI = nil
        devices = []
        playlists = []
        liked = []
        results = []
        message = nil
    }

    private func clearPlayback() {
        track = nil
        playing = false
        device = nil
    }
}

// MARK: - Requests

extension SpotifyClient {
    @discardableResult private func call(
        _ path: String,
        method: String = "GET",
        query: [String: String] = [:],
        body: [String: Any]? = nil
    ) async throws -> Data {
        if quietUntil > .now { throw Problem.rateLimited }

        var address = URLComponents(string: "https://api.spotify.com/v1" + path)!
        if !query.isEmpty { address.queryItems = query.map { .init(name: $0, value: $1) } }
        var request = URLRequest(url: address.url!)
        request.httpMethod = method
        request.timeoutInterval = 12
        request.setValue("Bearer \(try await account.accessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        switch http?.statusCode ?? 0 {
        case 200..<300:
            return data
        case 401:
            account.expireToken()
            throw Problem.other("Spotify needs a moment. Try again.")
        case 403:
            throw Problem.needsPremium
        case 404 where path.hasPrefix("/me/player"):
            throw Problem.noDevice
        case 429:
            let wait = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 10
            quietUntil = .now.addingTimeInterval(wait)
            throw Problem.rateLimited
        default:
            throw Problem.other("Spotify couldn’t do that.")
        }
    }

    private func fetch<Reply: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> Reply {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Reply.self, from: await call(path, query: query))
    }

    private func show(_ error: Error) {
        switch error {
        case Problem.noDevice:
            message = "Open Spotify on any device, then pick it here."
            Task { await loadDevices() }
        case Problem.needsPremium:
            message = "Spotify only allows remote control with Premium."
        case Problem.rateLimited:
            message = "Spotify asked us to slow down for a moment."
        case Problem.other(let text):
            message = text
        case SpotifyAccount.Problem.expired:
            signOut()
            message = "Your Spotify sign-in expired. Sign in again."
        default:
            message = "Can’t reach Spotify. Check your connection."
        }
    }
}

// MARK: - Reading

extension SpotifyClient {
    func load() async {
        guard signedIn else { return }
        await poll()
        await loadDevices()
        do {
            let playlistPage: SpotifyReply.Page<SpotifyReply.Playlist> = try await fetch(
                "/me/playlists",
                query: ["limit": "50"]
            )
            playlists = playlistPage.items.compactMap { $0?.item }
            let likedPage: SpotifyReply.Page<SpotifyReply.SavedTrack> = try await fetch(
                "/me/tracks",
                query: ["limit": "50"]
            )
            liked = likedPage.items.compactMap { $0?.track?.item }
        } catch {
            show(error)
        }
    }

    func loadDevices() async {
        let reply: SpotifyReply.Devices? = try? await fetch("/me/player/devices")
        if let reply { devices = reply.devices }
    }

    /// Asks what's playing. Failures are quiet, because it runs every few seconds.
    func poll() async {
        guard signedIn, !polling else { return }
        polling = true
        defer { polling = false }

        let player: SpotifyReply.Player
        do {
            player = try await fetch("/me/player", query: ["additional_types": "track,episode"])
        } catch is DecodingError {
            // An empty reply means nothing is playing anywhere.
            clearPlayback()
            return
        } catch SpotifyAccount.Problem.expired {
            show(SpotifyAccount.Problem.expired)
            return
        } catch {
            return
        }

        playing = player.isPlaying
        position = (player.progressMs ?? 0) / 1000
        device = player.device
        shuffle = player.shuffleState ?? false
        guard let playingTrack = player.item else { return }

        let item = playingTrack.item
        let changed = item.uri != trackURI
        trackURI = item.uri
        track = .init(
            title: item.title,
            artist: item.subtitle,
            length: (playingTrack.durationMs ?? 0) / 1000,
            artURL: item.art
        )
        if changed {
            let answer: [Bool]? = try? await fetch("/me/library/contains", query: ["uris": item.uri])
            saved = answer?.first ?? false
        }
    }

    func search(_ text: String) async {
        guard !text.isEmpty else {
            results = []
            return
        }
        do {
            let reply: SpotifyReply.Search = try await fetch(
                "/search",
                query: ["q": text, "type": "track,playlist", "limit": "10"]
            )
            let tracks = reply.tracks?.items.compactMap { $0?.item } ?? []
            let playlists = reply.playlists?.items.compactMap { $0?.item } ?? []
            results = tracks + playlists
        } catch {
            if !Task.isCancelled { show(error) }
        }
    }

    /// Moves the position on between polls.
    func advance(_ seconds: Double) {
        if playing { position = min(position + seconds, track?.length ?? .infinity) }
    }
}

// MARK: - Control

extension SpotifyClient {
    /// Runs a command, then reads back what Spotify did with it.
    private func perform(_ command: @escaping () async throws -> Void) {
        message = nil
        Task {
            do {
                try await command()
                try? await Task.sleep(for: .milliseconds(450))
                await poll()
            } catch {
                show(error)
            }
        }
    }

    func toggle() {
        let wasPlaying = playing
        playing.toggle()
        perform {
            do {
                try await self.call("/me/player/\(wasPlaying ? "pause" : "play")", method: "PUT")
            } catch {
                self.playing = wasPlaying
                throw error
            }
        }
    }

    func next() {
        perform { try await self.call("/me/player/next", method: "POST") }
    }

    func previous() {
        if position > 4 {
            seek(0)
        } else {
            perform { try await self.call("/me/player/previous", method: "POST") }
        }
    }

    func seek(_ seconds: Double) {
        position = seconds
        let milliseconds = String(Int(seconds * 1000))
        perform { try await self.call("/me/player/seek", method: "PUT", query: ["position_ms": milliseconds]) }
    }

    func toggleShuffle() {
        shuffle.toggle()
        let state = String(shuffle)
        perform { try await self.call("/me/player/shuffle", method: "PUT", query: ["state": state]) }
    }

    func toggleSaved() {
        guard let trackURI else { return }
        let wasSaved = saved
        saved.toggle()
        perform {
            do {
                try await self.call(
                    "/me/library",
                    method: wasSaved ? "DELETE" : "PUT",
                    query: ["uris": trackURI]
                )
            } catch {
                self.saved = wasSaved
                throw error
            }
        }
    }

    func transfer(to device: Device) {
        guard let id = device.id else { return }
        perform {
            try await self.call("/me/player", method: "PUT", body: ["device_ids": [id], "play": true])
            await self.loadDevices()
        }
    }

    /// Plays a playlist, or a song and whatever follows it in `list`.
    func play(_ item: Item, in list: [Item] = []) {
        let body: [String: Any]
        if item.isTrack {
            let queue = list.firstIndex(of: item).map { Array(list[$0...]) } ?? [item]
            body = ["uris": queue.map(\.uri)]
        } else {
            body = ["context_uri": item.uri]
        }
        perform {
            do {
                try await self.call("/me/player/play", method: "PUT", body: body)
            } catch Problem.noDevice {
                // Spotify is open somewhere but idle. Wake the first device.
                await self.loadDevices()
                guard let id = self.devices.first?.id else { throw Problem.noDevice }
                try await self.call("/me/player/play", method: "PUT", query: ["device_id": id], body: body)
            }
        }
    }
}
