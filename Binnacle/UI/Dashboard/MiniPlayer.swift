import SwiftUI

struct MiniPlayer: View {
    @Environment(AppModel.self) private var app
    var small = false

    var body: some View {
        HStack(spacing: 12) {
            Button {
                app.panel = .music
            } label: {
                HStack(spacing: 12) {
                    Artwork(track: app.music.track, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.music.track?.title ?? (app.music.connected ? "Nothing playing" : "Connect music"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text(app.music.track?.artist ?? app.music.source.title)
                            .font(.footnote)
                            .foregroundStyle(Theme.dim)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }.contentShape(.rect)
            }.buttonStyle(PressStyle())
            if app.music.connected, !small || app.music.track != nil {
                Button {
                    app.music.toggle()
                } label: {
                    Image(systemName: app.music.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 20))
                        .frame(width: 44, height: 48)
                }.accessibilityLabel(app.music.playing ? "Pause" : "Play")
                if !small {
                    Button {
                        app.music.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 18))
                            .frame(width: 44, height: 48)
                    }.accessibilityLabel("Next track")
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(8)
        .background(Theme.panel, in: .rect(cornerRadius: 18, style: .continuous))
    }
}
