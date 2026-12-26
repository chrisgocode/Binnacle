import MediaPlayer
import MusicKit
import SwiftUI

struct MusicPanel: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""

    var body: some View {
        @Bindable var settings = app.settings
        PanelScroll {
            PanelHeader(title: "Music") {
                Picker("Service", selection: $settings.prefs.musicSource) {
                    ForEach(MusicSource.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
            }
            if app.music.connected {
                NowPlaying()
                if app.music.demo {
                    Text("These tracks are placeholders for the demo drive.")
                        .font(.footnote)
                        .foregroundStyle(Theme.dim)
                } else {
                    if app.music.source == .spotify { SpotifyDevices() }
                    if let message = message {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(Theme.ink)
                            .card(14)
                    }
                    if !app.locked {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                            TextField("Search \(app.music.source.title)", text: $query)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                            if !query.isEmpty {
                                Button {
                                    query = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill").frame(width: 40, height: 44)
                                }.accessibilityLabel("Clear search")
                            }
                        }
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 16)
                        .frame(height: 52)
                        .background(Theme.panel, in: .rect(cornerRadius: 16, style: .continuous))
                    }
                    if app.music.source == .apple {
                        AppleLibrary(searching: !query.isEmpty)
                    } else {
                        SpotifyLibrary(searching: !query.isEmpty)
                    }
                }
            } else if app.music.source == .apple {
                EmptyNote(
                    symbol: "music.note",
                    title: "Connect Apple Music",
                    detail: "Control playback and browse your playlists and albums.",
                    button: app.music.apple.authorization == .denied ? "Open Settings" : "Allow access"
                ) { app.music.apple.authorize() }.background(
                    Theme.panel,
                    in: .rect(cornerRadius: 22, style: .continuous)
                )
            } else {
                SpotifySetup()
            }
        }
        .onChange(of: settings.prefs.musicSource) {
            query = ""
            app.music.start()
        }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled || !app.music.connected || app.music.demo { return }
            if app.music.source == .apple {
                await app.music.apple.search(query)
            } else {
                await app.music.spotify.search(query)
            }
        }
    }

    private var message: String? { app.music.source == .apple ? app.music.apple.message : app.music.spotify.message }
}

struct NowPlaying: View {
    @Environment(AppModel.self) private var app
    @State private var drag: Double?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 28) {
                Artwork(track: app.music.track, size: 230)
                controls.frame(minWidth: 300)
            }
            VStack(spacing: 20) {
                Artwork(track: app.music.track, size: 230)
                controls
            }
        }
        .frame(maxWidth: .infinity)
        .card(22)
    }

    private var controls: some View {
        let track = app.music.track
        let length = max(1, track?.length ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(track?.title ?? "Nothing playing")
                        .font(.system(size: 26, weight: .semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(track?.artist ?? "Pick something below")
                        .font(.title3)
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if app.music.source == .spotify, !app.music.demo, track != nil {
                    let spotify = app.music.spotify
                    Button {
                        spotify.toggleSaved()
                    } label: {
                        Image(systemName: spotify.saved ? "heart.fill" : "heart")
                            .font(.title2)
                            .foregroundStyle(spotify.saved ? Theme.accent : Theme.ink)
                            .frame(width: 48, height: 48)
                    }.accessibilityLabel(spotify.saved ? "Remove from Liked Songs" : "Save to Liked Songs")
                }
            }
            Slider(value: .init(get: { min(length, drag ?? app.music.position) }, set: { drag = $0 }), in: 0...length) {
                isDragging in
                if !isDragging, let target = drag {
                    app.music.seek(target)
                    drag = nil
                }
            }
            .disabled(track == nil)
            .accessibilityLabel("Position")
            HStack {
                Text(time(drag ?? app.music.position))
                Spacer()
                Text(time(track?.length ?? 0))
            }
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(Theme.dim)
            .padding(.top, -10)
            HStack(spacing: 18) {
                if app.music.source == .spotify, !app.music.demo {
                    let spotify = app.music.spotify
                    button("shuffle", "Shuffle", 20) { spotify.toggleShuffle() }.foregroundStyle(
                        spotify.shuffle ? Theme.accent : Theme.ink
                    )
                }
                Spacer(minLength: 0)
                button("backward.fill", "Previous track", 28) { app.music.previous() }
                Button {
                    app.music.toggle()
                } label: {
                    Image(systemName: app.music.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(.white)
                        .frame(width: 76, height: 76)
                        .background(Theme.accent, in: .circle)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(app.music.playing ? "Pause" : "Play")
                button("forward.fill", "Next track", 28) { app.music.next() }
                Spacer(minLength: 0)
            }.foregroundStyle(Theme.ink)
        }
    }

    private func button(_ symbol: String, _ label: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View
    {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 58, height: 64)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private func time(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct CoverGrid<Items: RandomAccessCollection, Cell: View>: View where Items.Element: Identifiable {
    var title: String
    var items: Items
    @ViewBuilder var cell: (Items.Element) -> Cell

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title3.weight(.semibold))
                ScrollView(.horizontal) { LazyHStack(alignment: .top, spacing: 14) { ForEach(items) { cell($0) } } }
                    .scrollIndicators(.hidden)
            }
        }
    }
}

struct SongRow: View {
    var title: String
    var subtitle: String
    var artURL: URL?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Artwork(track: .init(title: title, artist: subtitle, length: 0, artURL: artURL), size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.medium))
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.dim)
                }.lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.ink)
            .frame(minHeight: 60)
            .contentShape(.rect)
        }.buttonStyle(PressStyle())
    }
}

struct AppleLibrary: View {
    @Environment(AppModel.self) private var app
    var searching: Bool

    var body: some View {
        let music = app.music.apple
        if searching {
            VStack(spacing: 0) {
                ForEach(music.results) { song in
                    SongRow(
                        title: song.title,
                        subtitle: song.artistName,
                        artURL: song.artwork?.url(width: 160, height: 160)
                    ) {
                        music.play(song)
                    }
                }
            }
        }
        CoverGrid(title: "Playlists", items: music.playlists) { AppleCover(collection: $0) }
        CoverGrid(title: "Albums", items: music.albums) { AppleCover(collection: $0) }
        if music.libraryLoaded && music.playlists.isEmpty && music.albums.isEmpty && !searching {
            EmptyNote(
                symbol: "square.stack",
                title: "Your library is empty on this device",
                detail: "Music you add in the Music app shows up here."
            )
        }
    }
}

private struct AppleCover: View {
    @Environment(AppModel.self) private var app
    var collection: AppleCollection
    @State private var art: UIImage?

    var body: some View {
        Button {
            app.music.apple.play(collection)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Artwork(
                    track: .init(title: collection.title, artist: collection.subtitle, length: 0, art: art),
                    size: 140
                )
                Text(collection.title).font(.subheadline.weight(.semibold))
                Text(collection.subtitle)
                    .font(.footnote)
                    .foregroundStyle(Theme.dim)
            }
            .lineLimit(1)
            .frame(width: 140, alignment: .leading)
            .foregroundStyle(Theme.ink)
        }
        .buttonStyle(PressStyle())
        .task { if art == nil { art = await collection.cover() } }
    }
}

struct SpotifyLibrary: View {
    @Environment(AppModel.self) private var app
    var searching: Bool

    var body: some View {
        let spotify = app.music.spotify
        if searching {
            VStack(spacing: 0) {
                ForEach(spotify.results) { item in
                    SongRow(
                        title: item.title,
                        subtitle: item.isTrack ? item.subtitle : "Playlist by \(item.subtitle)",
                        artURL: item.art
                    ) {
                        spotify.play(item)
                    }
                }
            }
        }
        CoverGrid(title: "Playlists", items: spotify.playlists) { playlist in
            Button {
                spotify.play(playlist)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Artwork(track: .init(title: playlist.title, artist: "", length: 0, artURL: playlist.art), size: 140)
                    Text(playlist.title).font(.subheadline.weight(.semibold))
                    Text(playlist.subtitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.dim)
                }
                .lineLimit(1)
                .frame(width: 140, alignment: .leading)
                .foregroundStyle(Theme.ink)
            }.buttonStyle(PressStyle())
        }
        if !spotify.liked.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Liked Songs").font(.title3.weight(.semibold))
                ForEach(spotify.liked) { item in
                    SongRow(title: item.title, subtitle: item.subtitle, artURL: item.art) {
                        spotify.play(item, in: spotify.liked)
                    }
                }
            }
        }
    }
}

struct SpotifyDevices: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        let spotify = app.music.spotify
        HStack(spacing: 12) {
            Menu {
                ForEach(spotify.devices) { device in
                    Button {
                        spotify.transfer(to: device)
                    } label: {
                        Label(
                            device.name,
                            systemImage: device.isActive
                                ? "checkmark"
                                : device.type == "Smartphone"
                                    ? "iphone" : device.type == "Tablet" ? "ipad" : "hifispeaker"
                        )
                    }
                }
                Button("Look again", systemImage: "arrow.clockwise") { Task { await spotify.loadDevices() } }
            } label: {
                Label(
                    spotify.device.map { "Playing on \($0.name)" } ?? "Choose where to play",
                    systemImage: "hifispeaker.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 48)
            }
            Spacer(minLength: 0)
            Button("Open Spotify") { openURL(URL(string: "spotify:")!) }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 48)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 16)
        .background(Theme.panel, in: .rect(cornerRadius: 16, style: .continuous))
        .task { await spotify.loadDevices() }
    }
}

struct SpotifySetup: View {
    @Environment(AppModel.self) private var app
    @State private var copied = false

    var body: some View {
        @Bindable var settings = app.settings
        VStack(alignment: .leading, spacing: 18) {
            Text("Connect Spotify").font(.title2.weight(.semibold))
            Text(
                "Spotify needs a free personal key, called a Client ID. You set it up once, and it needs a Premium account."
            ).foregroundStyle(Theme.dim)
            step(1, "Open the Spotify dashboard and create an app. Choose Web API.") {
                Link("Open dashboard", destination: URL(string: "https://developer.spotify.com/dashboard")!).font(
                    .headline
                )
            }
            step(2, "Paste this as the redirect URI.") {
                Button {
                    UIPasteboard.general.string = SpotifyAccount.redirect
                    copied = true
                } label: {
                    Label(copied ? "Copied" : SpotifyAccount.redirect, systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.callout.monospaced())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }.frame(minHeight: 44)
            }
            step(3, "Copy the Client ID here.") {
                TextField("Client ID", text: $settings.prefs.spotifyClientID)
                    .font(.callout.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .background(Theme.raised, in: .rect(cornerRadius: 14, style: .continuous))
                    .disabled(app.locked)
            }
            if let message = app.music.spotify.message {
                Text(message)
                    .foregroundStyle(Theme.alarm)
                    .font(.subheadline)
            }
            Button("Sign in to Spotify") { app.music.spotify.signIn() }
                .buttonStyle(BigButton())
                .disabled(app.locked)
        }.card(22)
    }

    private func step<Content: View>(_ number: Int, _ text: String, @ViewBuilder _ content: () -> Content) -> some View
    {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("\(number)")
                .font(.dial(17))
                .foregroundStyle(Theme.accent)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                content()
            }
        }
    }
}
