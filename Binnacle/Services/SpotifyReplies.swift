import Foundation

/// The parts of Spotify's Web API replies the app reads. Keys are converted from snake_case.
enum SpotifyReply {
    struct Image: Decodable { let url: String }
    struct Artist: Decodable { let name: String }
    struct Album: Decodable { let images: [Image]? }

    /// A song or a podcast episode.
    struct Track: Decodable {
        let uri: String
        let name: String
        let durationMs: Double?
        let artists: [Artist]?
        let album: Album?
        /// Episodes carry their own images; songs have the album's.
        let images: [Image]?

        var item: SpotifyClient.Item {
            .init(
                uri: uri,
                title: name,
                subtitle: (artists ?? []).map(\.name).joined(separator: ", "),
                art: (album?.images ?? images)?.first.flatMap { URL(string: $0.url) },
                isTrack: true
            )
        }
    }

    struct Playlist: Decodable {
        struct Owner: Decodable { let displayName: String? }

        let uri: String
        let name: String
        let images: [Image]?
        let owner: Owner?

        var item: SpotifyClient.Item {
            .init(
                uri: uri,
                title: name,
                subtitle: owner?.displayName ?? "Playlist",
                art: images?.first.flatMap { URL(string: $0.url) },
                isTrack: false
            )
        }
    }

    /// Spotify leaves nulls in lists where something is no longer available.
    struct Page<Element: Decodable>: Decodable { let items: [Element?] }

    struct SavedTrack: Decodable { let track: Track? }
    struct Devices: Decodable { let devices: [SpotifyClient.Device] }

    struct Search: Decodable {
        let tracks: Page<Track>?
        let playlists: Page<Playlist>?
    }

    struct Player: Decodable {
        let isPlaying: Bool
        let progressMs: Double?
        let item: Track?
        let device: SpotifyClient.Device?
        let shuffleState: Bool?
    }
}
